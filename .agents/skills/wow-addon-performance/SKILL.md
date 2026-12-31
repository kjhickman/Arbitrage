---
name: wow-addon-performance
description: Performance rules for World of Warcraft addon Lua on the Mainline-family clients (Retail, WoW Forever). Use when writing, refactoring, or reviewing addon code that runs on events, timers, OnUpdate, tooltips, scrolling lists, auction house scans, item loading, SavedVariables, or large data tables, or when measuring an addon's CPU time or memory.
---

# WoW addon performance

WoW runs every addon's Lua on the render thread, in one shared Lua 5.1 state (PUC Lua, not LuaJIT). Lua time an addon spends in a frame is time that frame isn't drawn, and garbage it makes is collected for everyone. The client watches: `C_AddOnProfiler` is always on, and outside combat Blizzard checks every 10 seconds and can offer players a button to disable a slow addon.

Before applying anything here, read the project's conventions file if it has one (AGENTS.md says where). It names the repo's benchmark, profiling hooks and known hot spots, and wins where it disagrees with this skill.

## What decides cost

Cost is **how often code runs times how much it does**. Almost every real regression is one of these, in order:

1. **Work moved to a hotter place.** A computation that ran once per data change now runs per frame, per row drawn, per event, or per tooltip refresh. Or an O(n) step became O(n²): an insert into a sorted list, a remove from the front, `s = s .. x` in a loop.
2. **A big job in one frame.** Sorting, pricing, or decoding tens of thousands of records synchronously. 100k rows sort in about 120 ms on desktop Lua; the client is slower.
3. **UI churn.** Frames are never freed. Rows must be pooled or virtualized, a ScrollBox data provider must not be rebuilt or re-sorted per change, and layout must not be read back inside loops.
4. **Event storms.** A broad registration, or a full recompute on every `BAG_UPDATE`, `GET_ITEM_INFO_RECEIVED`, `ITEM_DATA_LOAD_RESULT`, or `MERCHANT_UPDATE`.
5. **Hot hooks.** Tooltip post-calls run on every tooltip, and again every 0.2 s while a bag item is hovered. `hooksecurefunc` hooks can never be removed.
6. **Garbage.** Tables, closures and strings made per call in a hot path. One table with hundreds of thousands of entries also makes the incremental collector pause for milliseconds.
7. **Load-time limits.** A Lua function or SavedVariables file holding more than 262,143 unique constants fails to load, and the next save erases the data.
8. **Micro-costs.** Global vs local lookups, `ipairs` vs numeric `for`, `table.insert` vs `t[#t+1]`. These matter only inside loops of 10k+ items or code that runs every frame.

Fix problems in that order. A refactor that respects 1–7 is safe even if it ignores 8.

## Principles

- **Zero cost when idle or hidden.** No OnUpdate script or ticker without pending work. A hidden panel does no work; it marks itself stale and catches up when shown. Register events for a window when it opens and unregister when it closes.
- **Work when data changes, not when it's read.** Precompute sort keys, display strings, indexes and per-item facts once per change, behind a version stamp or dirty flag. Reads in hot paths (tooltips, row initializers, comparators) are lookups.
- **Spread big work across frames with a time budget.** Use a coroutine resumed once per frame that yields when `debugprofilestop()` passes a deadline, checked between records, not inside tight inner loops. Never assume a job is small enough; data grows.
- **Keep bulk data as numbers and strings.** Prefer parallel arrays, numbered fields, packed numbers and text to a table per record. Index with integers rather than string keys built on the fly.
- **Measure, then state the numbers.** A performance claim without a before-and-after measurement is a guess. Report the worst frame and memory, not only the average.

## Before a refactor

1. List the hot paths the change touches: event handlers, OnUpdate, timers, tooltip hooks, row initializers, sort comparators, scan loops, login.
2. For each one, note how often it runs and what it costs now. The project file names the benchmark; take a baseline before editing.
3. Keep each hot path's frequency and complexity unchanged unless improving it is the point. Moving work "for clarity" from a cache into a getter is the most common regression.
4. Lock in cheap behavior with specs that count things: API calls per event, sorts per refresh, frames per job, data-provider resets. Counts are deterministic where timings aren't.

## Reviewing a diff

Name the hot path and the operation, e.g. "formats a money string per row per redraw", not "this is slow". Reject or question:

| Pattern | Why | Instead |
|---|---|---|
| A cached value now recomputed in a getter, initializer, comparator, or tooltip | Runs per row, per comparison (~14× per element in a 10k sort), or 5× a second | Compute on change; memoize with explicit invalidation |
| `DataProvider:Insert` in a loop, or a new provider per update | Each insert re-sorts and redraws synchronously | Build the array, sort once, `CreateIndexRangeDataProvider(#rows)` or one `InsertTable` |
| An API call, string building, or table lookup chain inside a sort comparator | Called about n·log₂n times | Precompute the key, then sort |
| `{}`, `{...}`, a closure, or `Item:CreateFromItemID` per row, event, or tooltip | Garbage at the hot path's rate | Hoist, reuse, or memoize per ID |
| Keys built as `id .. ":" .. q` in a loop | 13× slower than a nested or packed numeric key | `t[id][q]` or `id * 8 + q` |
| An OnUpdate or ticker that runs while there's no work | A Lua call every frame forever | Set it when work starts, clear it when done |
| A full recompute per storm event | One spike per event in a burst | Dirty flag and one flush per frame |
| A long synchronous loop over scan- or database-sized data | Freezes, risks "script ran too long" | Budgeted coroutine |
| Frames, font strings, or tooltips created per refresh | Never freed | Pool, ScrollBox, or create once |
| A new SavedVariables or generated-data shape with a table per record | Load time, memory, and the 262,143-constant wall | Numbers, text, chunked functions |
| `collectgarbage("collect")`, `UpdateAddOnMemoryUsage()`, or `debugprofilestart()` outside debug tools | Hitches the whole UI, or resets a clock other addons use | Remove |

## Myths: don't apply these

- **"`..` is slower than `string.format`."** One `a .. b .. c` expression is a single VM operation. Only `s = s .. x` in a loop is a problem; use a buffer and `table.concat`.
- **"`bit.*` is faster than arithmetic."** That's LuaJIT. In WoW, `bit.lshift` is a C call and `x * 2` is one opcode.
- **"`pairs` and `ipairs` allocate closures."** They don't. Numeric `for` is faster only because it makes no call per step.
- **"Localize every global for speed."** It saves a few nanoseconds per lookup; in-game, caching ten API globals saved 2.6%. Hoist lookups out of loops that run 10k+ times or every frame, and nowhere else for speed. Also, caching a Blizzard function at load bypasses hooks other addons add later.
- **"Force a garbage collection to free memory."** A full collection costs about 0.4 ms per MB of the whole UI's heap and frees nothing that wasn't going to be freed.
- **"Lower memory usage means faster."** Large static data costs little CPU. Allocation rate drives the collector; measure bytes allocated per operation instead.

Not worth a readability cost outside hot loops: `t[#t+1]` vs `table.insert`, `ipairs` vs numeric `for` on UI-sized lists, `x * 0.5` vs `x / 2`, flattening methods in cold code, pooling small tables, coroutines for jobs under a millisecond.

## Budgets: review triggers, not laws

| Where | Aim | Look closer above |
|---|---|---|
| Steady state with nothing happening | 0 ms per frame | Any per-frame work |
| An event handler | under 0.1 ms | 1 ms |
| A tooltip post-call, cache hit | no allocation, a few lookups | any loop or formatting |
| Background work per frame | 2–5 ms | 8 ms |
| A user-started burst per frame | under 10 ms | 16 ms (one 60 fps frame) |
| Any single frame | | 50 ms is a visible hitch; never exceed it |

## Tools

- Before calling a game API, check it exists on the target client with the `wow` MCP server's `wow_api_search` or `wow_api_diff`. Check event payloads with `wow_api_event_search`. Both API tools read the C API docs and report deprecated Lua shims as absent; `wow_ui_grep` the name in `Blizzard_Deprecated*` to find its replacement.
- Run `wow_lua_lint` with the target flavor on changed files and triage its notes. Known false positives: `api/unknown` on FrameXML Lua globals such as `CreateScrollBoxListLinearView`, `CreateIndexRangeDataProvider`, and `CreateDataProvider` (confirm with `wow_ui_grep`), and `onupdate-string-alloc`, which fires on any `SetScript("OnUpdate", ...)` line, including the correct pattern of setting and clearing it around a drag. The linter has no other performance rules; this skill carries them.
- Use `wow_ui_grep` and `wow_ui_read_file` to see how Blizzard's own UI does pooling, ScrollBox updates, and throttling.

## References

Read the one that matches the code you're touching:

| File | Read when |
|---|---|
| [references/hot-paths.md](references/hot-paths.md) | Events, timers, OnUpdate, tooltips, ScrollBox and data providers, frames and pools, item loading, hooks |
| [references/lua-costs.md](references/lua-costs.md) | Judging a Lua-level change: locals, closures, tables, strings, sorting, garbage, with measured numbers |
| [references/data-at-scale.md](references/data-at-scale.md) | Auction house scans, SavedVariables size, generated data addons, indexes, sorting large sets |
| [references/measuring.md](references/measuring.md) | Proving a change: in-game profiling, benchmarks outside the game, count-based specs |
| [references/forever-facts.md](references/forever-facts.md) | Any claim about the client: what's verified, what's reported, what's unverified, and how to re-check |
