# Data at scale

Auction house scans, large SavedVariables, generated data addons, and computations over tens of thousands of records. Timings are desktop PUC Lua 5.1.5 unless marked; use them as ratios.

## Lua 5.1 limits that hit data

| Limit | Value | Error |
|---|---|---|
| Unique constants per function (strings and numbers; keys and values both count; repeats are shared) | 262,143 (`MAXARG_Bx`) | `constant table overflow` |
| Registers per function | 250 (`MAXSTACK`) | `function or expression too complex` |
| Locals per function | 200 | `has more than 200 local variables` |
| Upvalues per function | 60 | `has more than 60 upvalues` |
| Syntax nesting | 200 (`LUAI_MAXCCALLS`) | `chunk has too many syntax levels` |
| Values returned or unpacked at once | about 8000 stack slots | `too many results to unpack` |

Measured: 262,142 unique string keys compile in one function; 270k fail. 600k unique keys split across three functions are fine. Nested list constructors fail at depth 5 when each level has 49 items before the child (register pressure from `LFIELDS_PER_FLUSH = 50`). `luac -p -l file.lua` prints the constant count of every function, so a check is a one-liner.

**A file's main chunk is one function. A SavedVariables file is one chunk.** Every limit above applies to them.

## SavedVariables

How they work:

- Each addon's SavedVariables load after its files run, then `ADDON_LOADED` fires for it. `## LoadSavedVariablesFirst: 1` reverses the order.
- They're written on logout, `/reload`, and quit, never during play. A crash loses everything since the last write. `PLAYER_LOGOUT` is the last chance to change what's written.
- Only strings, numbers, booleans and tables are saved. Two references to one table come back as two copies.
- Size costs parse time at login and serialize time at logout. Neither can yield.

The constant wall:

- There's no file-size limit, but over about 262,144 unique literal values in the file it fails with "constant table overflow" (Meorawr, WoWUIBugs #241). The SavedVariables global is then nil, the addon starts empty, and **the next save overwrites the file and its `.bak`**. On Forever in November 2026, AuctionDB lost users' whole price history this way at about 272k constants (mooreatv/AuctionDB #80, #83).
- `SAVED_VARIABLES_TOO_LARGE(addOnName)` fires when loading runs out of memory, and those variables won't be saved at next logout.

Keep them small:

- Store bulk data as text: one string is one constant however much it holds. Split it into pieces of a fixed number of records so no single string is enormous (TSM keeps pieces to 100k characters or less; the reason is unverified, but it's a safe habit).
- Keep stored strings printable. One Forever report says a 60 KB binary string came back empty, while Auctionator ships CBOR from `C_EncodingUtil.SerializeCBOR` in SavedVariables. Until that's resolved, text, or `C_EncodingUtil.EncodeBase64` over binary, is the safe choice.
- Store IDs and numbers, not item links or display strings, unless the link is the key.
- Don't save what you can recompute: profits, sorted lists, indexes, names, icons.
- Prune history by age and cap counts.
- For data that keeps growing, count constants or records before logout and trim to a budget below the wall (AuctionDB keeps 250,000 against 262,143).
- Detect a failed load, for example with a marker in a separate per-character SavedVariables file, and tell the player to keep the `.bak` before the next save.
- Volatile bulk data can live in a separate addon, so it has its own SavedVariables file and a failure there doesn't take settings with it.

## Generated data addons

When a tool writes a Lua file of data for the addon to load:

- Keep each generated function under about 60,000 unique constants, a quarter of the limit (LibItemDB's rule after it hit the wall at 175k in one function). Wrap blocks in their own functions:

```lua
local data = select(2, ...).data
do
  local function Block(t)
    t[2589] = "1520:340:20341"
    t[2592] = "4410:95:20341"
    -- ...up to the block's size
  end
  Block(data.prices)
end
```

- Write one statement per record (`t[id] = value`) or a hash of small tables. Avoid deeply nested list constructors.
- Test the generator: compile its output with Lua 5.1 and assert constant headroom.

Layout decides load time and memory. 100,000 items in five files, loaded fresh:

| Layout | Load | Held |
|---|---|---|
| `D[id] = { p = 1, q = 2, d = 3 }` | 97 ms | 26.4 MB |
| `D[id] = { 1, 2, 3 }` | 83 ms | 15.7 MB |
| three parallel tables `P[id]`, `Q[id]`, `Y[id]` | 107 ms | 15.0 MB |
| `D[id] = "1:2:3"`, decoded on access | 76 ms | 10.1 MB |
| one string per 20k-item chunk | 5 ms | 2.4 MB |

- Text decoded lazily is the cheapest to load. Decode per item or per chunk on first use, memoized; don't pattern-scan a large string on every lookup (44 µs each in a 20k-item chunk).
- An eager decode back into tables at login gives the savings back, and decoding a whole data set at once has tripped "script ran too long" for TSM. Decode lazily or in a budgeted worker.
- Tables taken over from the data addon can be used in place; copying tens of thousands of entries doubles memory until the original is collected. Drop the global reference once the data has been taken.
- `## LoadOnDemand: 1` with `C_AddOns.LoadAddOn(name)` defers a data addon until it's needed. Load it out of combat at a natural moment (a window opening); loading runs its files synchronously.

## Auction house scans

`C_AuctionHouse.ReplicateItems` returns every auction at once.

- On Forever, about 85k–240k auctions (one PvP realm: 237,636 auctions of 6,676 items).
- It's throttled to once per 15 minutes. The wiki says account-wide; AuctionDB says per client session, reset by a game restart. Unverified either way, so persist the time of your last request and count refused requests as attempts.
- `REPLICATE_ITEM_LIST_UPDATE` fires with the data, then again as item info loads, thousands of times. Act on the first one.
- `GetReplicateItemInfo(index)` returns 18 values, with `itemID` 17th and `hasAllInfo` 18th. `count`, `buyoutPrice`, and `itemID` are always there; names, quality, and links may not be yet.
- About 20% of auctions may have no link at read time, all filled in about 3 s later (AuctionDB, unverified).
- Full-scan commodity quantities can be 8–20% low on Forever (AuctionDB comment; unverified). Treat them as a lower bound.
- Copy what you need before `AUCTION_HOUSE_CLOSED`; the replicate data may go away.

Reading it:

| 240,000 fake auctions | Time | Held |
|---|---|---|
| `{ GetReplicateItemInfo(i) }` plus link plus wrapper table per auction | 244 ms | 136.4 MB |
| needed returns into flat parallel arrays | 20 ms | 12.0 MB |
| aggregate straight into per-item minimum and quantity | 23 ms | 0.3 MB |

- Read with locals from the multiple returns; never `{ ... }` per auction.
- Aggregate per integer item ID as you read. Keep a waiting auction as its index, a number, not a table.
- Fetch links only for items whose key needs them (gear with suffixes or bonus IDs). Memoize per item which kind it is.
- Dedupe item loads by item ID, cap how many are in flight, and retry missing ones later.
- Run it as a budgeted worker. The wiki's synchronous example froze for 2.6 s on 81k auctions.

Searches:

- `SendSearchQuery` and `SendSellSearchQuery` are limited to about 100 calls a minute, and Blizzard's docs say not to use them to query the whole auction house.
- Gate every query on `C_AuctionHouse.IsThrottledMessageSystemReady()` and send the next on `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`.
- The client keeps only the newest pending query, so a background search can clobber the player's own. Have one owner of queries, and yield to searches the player starts (hook `C_AuctionHouse.SendBrowseQuery` and friends to notice them).
- Searches for item keys the client hasn't cached are often ignored. Check `C_AuctionHouse.GetItemKeyInfo(itemKey)` first, and retry empty or partial results with a timeout.
- `*_RESULTS_ADDED` events fire per batch. Blizzard only sets a dirty flag on them and rebuilds once in OnUpdate, and only while shown.
- Buying and posting (`StartCommoditiesPurchase`, `PlaceBid`, `PostItem`, `CancelAuction`) need a hardware event: each must run from a click or key press.

## Derived data

- Build reverse indexes once (recipes by reagent, recipes by output) and update them for what changed, instead of rescanning.
- When an input changes, mark only the dependents dirty and recompute those in a budgeted pass. Recompute everything only after a full scan, and spread that across frames too.
- One version number invalidates every downstream cache (tooltip lines, rows, profits) in O(1). Bump it on change; check it on read.
- Within one evaluation, look up each input once. TSM found that price-source lookups dominated its custom price cost, and caches them per evaluation.
- Pause change notifications during a batch and send one at the end.
- Integer keys in hot paths. Never call C APIs in inner loops over data you already have.

## Large lists

- Keep your own array of rows with numbered fields (`row[FIELD_PRICE]`) when rows run into the tens of thousands; named fields cost a hash part per row. In one addon, tens of thousands of rows with 19 named fields took 70 MB; switching to numbered fields was part of the change that more than halved it.
- Precompute display strings and sort keys when the row is built.
- Sort once per data or sort-column change; filter the sorted array without re-sorting.
- Use `CreateIndexRangeDataProvider(#rows)` with `ScrollBoxConstants.RetainScrollPosition` and a fixed `SetElementExtent`. See hot-paths.md for why per-row `Insert` is quadratic.
- Let rows go while the list is hidden and rebuild on show, if they're large.
