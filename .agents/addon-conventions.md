# Arbitrage addon conventions

This repo's specifics for the `wow-addon-performance` and `wow-addon-style` skills. Where this file and a skill disagree, this file wins. AGENTS.md covers layout, checks, the changelog, and commits.

## Layout and load order

- Every file in `src/` starts with `local _, ns = ...` (or `local addonName, ns = ...` when it needs the name) and defines one module table named after the file: `ns.Scan = {}` in `Scan.lua`.
- Public functions are `function ns.Scan.Start()`; helpers are `local function`. Module state is file-level locals.
- `Arbitrage.toc` loads the UI first and the data layer after it, with `Main.lua` in the middle. A file may cache another module's function at file scope only if that module loads earlier (`local FormatMoney = ns.ItemTable.FormatMoney` in `OpportunityTable.lua`); otherwise it calls `ns.Other.Fn()` at call time.
- `ns.Print` is defined in `Terminology.lua`, the first file, so every file can use it.
- Globals: the `ARBITRAGE_*` SavedVariables, `SLASH_ARBITRAGE1` and `SlashCmdList.ARBITRAGE` (`Main.lua`), and `Arbitrage_OnAddonCompartmentClick` (`Window.lua`). `.luacheckrc` lists which file may write each one; every WoW global read goes in `read_globals`.

## Lifecycle

`Main.lua`'s `ADDON_LOADED` handler is the one entry point. It calls, in order, each module's:

- `Init()`: load and validate its SavedVariables, run migrations.
- `Register()`: register events and install hooks.

Later:

- `Create(parent, ...)` builds UI lazily, on first show, and returns a handle.
- `Refresh()` redraws only if visible; hidden panels catch up when shown.

`PLAYER_LOGIN` isn't used.

## Style decisions, and what's mid-migration

Some existing patterns predate the style skill. New code follows the skill; old code changes when a task rewrites it, not opportunistically.

| Topic | Existing code | New code |
|---|---|---|
| Event dispatch | One `OnEvent` per module with an `if event == ... elseif` chain | A local `handlers` table keyed by event, called as `handlers[event](...)` without using `self`. The spec fake in `tests/support/Environment.lua` passes `nil` as the frame. |
| Components | Factories returning a table of closures (`ns.ItemTable.Create`, `PriceChart`, `ItemDetails`) | Mixins with an `Init`. Add `Mixin` and `CreateFromMixins` to `.luacheckrc`, and the shim from the style skill's frameworks reference to the spec environment. Don't convert `ItemTable.lua` as a side effect of another change; it's 1,400 lines. |
| Notifying other modules | Data modules call UI refreshers directly (`Scan` → `OpportunityPanel.RefreshScanStatus`, `Vendor` → `DatabaseIndex`), and `ShoppingList.OnChange` keeps its own listener list | CallbackHandler-1.0 (already loaded by the TOC through LibDBIcon) behind one events module. Specs load `libs/LibAHTab/LibStub/LibStub.lua` and the CallbackHandler file, with `securecallfunction` calling straight through. "Prices changed" is the first candidate: `Main.RefreshPrices`, `/arb forget`, `RecipeCapture`, and `Vendor` each refresh a different set of panels today. |
| Waiting for another addon | `CraftingWindow` and `TrainerWindow` register `ADDON_LOADED` by hand and never unregister | `EventUtil.ContinueOnAddOnLoaded`, as `AuctionHouseBuy` and `WhatsTraining` do. |

Settled, keep doing:

- PascalCase for every function, local ones included; camelCase locals, fields and config keys; UPPER_SNAKE constants and constant lookup sets; `Arbitrage`-prefixed annotation classes (`---@class ArbitrageScanStatus`).
- Fields added to Blizzard's or other addons' frames start with `arbitrage` (`row.arbitrageProfit`).
- Annotations use TSM's wowlua-ls syntax, configured in `.wowluarc.json` for flavor `forever`. `---@type ArbitrageDatabaseRoot!` marks a local set in `Init` as non-nil afterwards. Frames with added fields get their own class.
- A plain-language comment above each function and non-obvious constant says why, in the player's vocabulary. Tuning constants carry their units and the measurement behind them, like `MAX_REPLICATE_ROWS_PER_FRAME` in `Scan.lua`.
- Metatables only for weak caches (`setmetatable({}, { __mode = "k" })`).
- `pcall` only around other addons' APIs (DisenchantBuddy) and events the client might not have (`AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED` in `Scan.lua`).

## Words players see

- Labels and definitions come from `ns.Terminology` (`{ label, definition }` entries), including column headers, settings checkboxes, tooltip labels, and scan messages. A few labels are still hard-coded in `Tooltip.lua`, `DatabasePanel.lua`, `ItemDetails.lua`, and `PriceChart.lua`; move them when touching those lines.
- Prices are "Typical" and "Current" to players. Older internal names (`marketValue`, `buyout`) stay in code and saved data; don't rename stored keys without a migration.
- Chat goes through `ns.Print`.

## Long-running work

The established shape, in `Scan.lua` and `DatabaseIndex.lua`:

- A coroutine per job, resumed once a frame with `workerDeadline = debugprofilestop() + ns.Config.Get("scanWorkBudget")`. The player sets the budget, 4–20 ms, default 10, as **Scan Work Per Frame**.
- `Checkpoint()` yields once the deadline passes. Call it between items, not inside per-item inner loops. A per-frame row cap backs up the deadline (`MAX_REPLICATE_ROWS_PER_FRAME = 2000`).
- A generation counter or identity check drops a worker that's been replaced (`if scanWorker ~= activeWorker then return end`). On error, `Reset()`, then `error(message, 0)`.
- A job only a panel needs stops while the panel is hidden and continues when it shows, as `DatabaseIndex`'s `Tick` does.
- Writing results and applying them to the view happen in separate frames, so nothing reads half-applied state.
- Every long job reports to `ns.Profile`: `Start(job, stage)`, `Stage`, `Resume(job, clock)` and `Pause(job)` around each resume, `Size(job, count, unit)`, `Finish(job)`. Add new jobs to `JOB_ORDER` in `Profile.lua` and a scenario to `scripts/bench/Bench.lua`.

## Events, timers and item data

- Bursts are coalesced with a pending flag and `C_Timer.After(0, ...)` (`OpportunityPanel`, `CraftingWindow`, `TrainerWindow`, `ShoppingPanel`), or throttled to twice a second for item-load storms (`DatabasePanel`).
- `C_Timer.After` callbacks are invalidated with a token table (`local mine = {}; token = mine`) or a generation counter; no timer handles are kept.
- OnUpdate is set only while dragging or hovering and cleared on stop and hide (`ItemTable` column drag and resize, `PriceChart` hover). `Scan.lua`'s always-on OnUpdate is the exception, and a known hot spot.
- `C_Item.IsItemDataCachedByID` before `C_Item.GetItemInfo`, since asking for an uncached item requests it.
- Item loads are tracked in a requested set and answered on `ITEM_DATA_LOAD_RESULT` or `GET_ITEM_INFO_RECEIVED`. Names are requested only for visible rows, `NAME_REQUESTS_PER_FRAME = 50` (`DatabaseIndex.lua`), with at most `MAX_ITEMS_LOADING = 500` in flight during a scan (`Scan.lua`).

## Data shapes

- Saved scans are text, `ITEMS_PER_PIECE = 20000` items per string (`Database.lua`), so the game loads a few strings instead of a table per item. Keep stored strings printable.
- Item history is one flat number list per item, with day totals packed as `total * 1024 + count`.
- Database rows use numbered fields (`row[Field.marketValue]`); only `dbKey`, `itemID` and `link` are named.
- A scan waiting on item data keeps each auction as its index, a number.
- At login, the view takes over `ARBITRAGE_IMPORT`'s tables in place instead of copying, then sets the global to nil.
- The Companion writes `Arbitrage_Data` in function-wrapped chunks to stay under 262,143 constants per function (`companion/app/src/saved_variables/codec.rs`). Keep that true for any new generated table.
- Per-item facts that can't change are memoized in module tables: grey items (`Database.lua`), item kinds (`Scan.lua`), disenchant results (`Disenchant.lua`), day weights (`RollingMarketValue.lua`).

## Lists

`ItemTable.lua` is the reference:

- `WowScrollBoxList` with `CreateIndexRangeDataProvider(#items)`. Rows look up items by index.
- Sorting packs each row's key into one number, or a string with a zero-padded rank, so `table.sort` runs without a comparator.
- Rows read in the background are sorted there too, with `SortAhead`, so showing them doesn't sort tens of thousands in one frame. Clicking a header still does.
- Filtering narrows the sorted list without sorting again. A redraw is skipped when the shown items didn't change.
- Rows initialize once (`arbitrageInitialized`), cells are created the first time their column shows, and only visible rows request item data.
- Opportunities prices nothing while no panel is visible, and the Database tab lets its rows go when a scan changes prices while it's hidden.
- Recipes and vendor prices only move craft costs, so they call `DatabaseIndex.InvalidateCrafts()`, which updates rows in place. Only a scan needs `Invalidate()`, which reads every row again.

## Measuring

- `just bench` runs the addon's files in a fake client (`scripts/bench/Client.lua`) on synthetic data shaped like one player's (`scripts/bench/Data.lua`). It covers login, a Full Scan, a Quick Scan, the Opportunities and Database tabs, sorting and searching, a vendor visit, and the `/arb profile bench` lookups.
- For any change to a hot path:

```sh
just bench --runs 10 --out .bench/baseline.lua   # before editing
just bench --runs 5 --compare .bench/baseline.lua
```

- `--compare` exits 1 when a figure got more than 15% and 2 ms slower, or more than 2% and 0.25 MB bigger. One run wanders by about 10%, so compare medians. `.bench/` is gitignored.
- `--saved` and `--data` (or `ARBITRAGE_SAVED_VARIABLES` and `ARBITRAGE_DATA`) run it on a real `SavedVariables/Arbitrage.lua` and `Arbitrage_Data/Database.lua`, read only.
- **Not covered by the bench:** item tooltips, the profession, trainer and What's Training windows, the shopping list, recipe capture. Changes there need a new scenario or an in-game check.
- In game: `/arb profile` shows each job's last run; `/arb profile trace` adds memory at every stage (and hitches); `/arb profile gc`; `/arb profile bench` runs the lookup benchmarks.
- Bench numbers come from desktop Lua 5.1; the client is slower and its tables take about a third more memory.

## Specs

- `local NewEnvironment = dofile("tests/support/Environment.lua")`, then in `before_each`: a fresh environment, `setfenv(1, environment)`, `ns = {}`, fakes as globals, and `assert(loadfile("src/X.lua"), "loads X.lua")("Arbitrage", ns)`. Each `it` starts with `setfenv(1, environment)`.
- `environment.FakeEventFrames()` returns `Fire(event, ...)`, which asserts the event was registered.
- `tests/support/AuctionHouseHarness.lua` loads the real UI files over stubbed data modules, with faithful frame fakes, `RunTimers` (one frame) and `RunAllTimers`.
- Performance is guarded by counts, never timings. Existing examples: rows read per frame at a given budget, items loading at once, sorts per filter change (by wrapping `table.sort` in the environment), `SetDataProvider` calls per refresh, "reads an item's quality only once".
- `luacheck` checks `src/` only (`include_files`). wowlua-ls is configured but runs in neither `just check` nor CI.

## Changelog for performance work

A change players notice gets a `CHANGELOG.md` entry under `## Unreleased` / `### Addon`, with before-and-after numbers in players' words, e.g. "A Full Scan on a busy Auction House needs about 23 MB extra instead of 56, and its longest frame dropped from about 50 ms to about 20."

## Known hot spots

Found on 2026-12-02. Don't make these worse; when one is fixed, delete its line.

- `Tooltip.lua`: the item post-call recomputes everything with no cache, about 5 times a second while a bag item is hovered (link keys up to 5 times, Typical twice, two craft plans, three disenchant valuations).
- `Scan.lua`: OnUpdate runs every frame of every session, even with the Auction House closed.
- `Database.GetStatus()` walks every item, on every Opportunities refresh and while the scan button's tooltip is open.
- `Opportunities.Get` prices every craft in one frame, twice with a Profession or Crafter filter, without memoizing reagent prices.
- `RollingMarketValue.Get({ tostring(id) })` allocates about 0.8 KB a call; `RecipeBook.GetRecipes` and friends return a new `{}` on a miss; `Disenchant.IsAvailable` loops characters on every call.
- `TRADE_SKILL_LIST_UPDATE` rebuilds the recipe index and three panels per event; `DatabasePanel` handles both item-load events, so twice per load.
- `TrainerWindow` re-prices each row on every update; `ItemTable`'s `PopulateRow` allocates a table per row draw.
