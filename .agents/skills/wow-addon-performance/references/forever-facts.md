# Client facts, with their evidence

Facts about the client that the rest of this skill relies on, each with where it came from and when. Clients patch without notice, so treat anything **reported** or **unverified** as a lead, and re-check anything that matters before building on it.

Status:

- **verified**: read in Blizzard's shipped UI source or API documentation for the client (via the `wow` MCP server), or reproduced in Lua 5.1.
- **reported**: stated by a named source (wiki, Blizzard post, a shipping addon's code or issue), not checked first-hand.
- **unverified**: inferred, or sources disagree.

Checked 2026-12-02 against Forever client 1.60.1 (UI source synced 2026-11-20) unless noted.

## The client

| Fact | Status | Source | Re-check |
|---|---|---|---|
| WoW: Forever is Interface 16001, client 1.60.1, internal name Camelot, `WOW_PROJECT_ID` 18. TOC suffixes `_Forever` and `_Camelot`. | reported | warcraft.wiki.gg TOC_format; Tautellini forever-addon-development.md | `/run print(GetBuildInfo()) print(WOW_PROJECT_ID)` |
| Forever is in the Mainline code family and "shares Mainline WoW's UI architecture, including the vast majority of APIs available in 12.1.5". Classic Era addons don't load. | reported | Blizzard, 2026-09-15, quoted on warcraft.wiki.gg Patch_1.60.1/API_changes | `wow_api_diff` for any API |
| Midnight's addon restrictions, secret values included, are active on Forever. | reported | same Blizzard post | `C_Secrets.HasSecretRestrictions()` |
| Forever adds `import(moduleName)` (formerly `require`) and `C_DateAndTime.IsDayTime`; neither exists on Retail. | verified | `wow_api_diff` | `wow_api_diff` |
| The Auction House, Item, and TradeSkillUI API docs carry no secret-return annotations. | verified | grep of `Blizzard_APIDocumentationGenerated` | `wow_ui_grep "SecretReturns"` in those files |
| `C_AuctionHouse.StartCommoditiesPurchase`, `PlaceBid`, `PostItem`, `PostCommodity`, `CancelAuction` are restricted: they need a hardware event. | verified (`HasRestrictions`) / reported (hardware event: wiki) | AuctionHouseDocumentation.lua; warcraft.wiki.gg | `wow_api_search` |
| GUID server and spawn parts are obfuscated per session on Forever; trial accounts can't send addon messages. | reported | warcraft.wiki.gg Patch_1.60.1/API_changes | |

## Lua and runtime

| Fact | Status | Source | Re-check |
|---|---|---|---|
| Lua is a modified PUC Lua 5.1, not LuaJIT. No `io`, `os`, `debug`, `require`, `load`, `loadfile`, `dofile`, `string.dump`. | verified | warcraft.wiki.gg Lua_functions; API index | `wow_api_search` |
| Mainline has `table.create`, `table.count`, `table.isempty`, `table.keys`, `table.values`, `table.removeunordered`, `string.contains`, `string.startswith`, `math.clamp` in C. | verified | API index (LuaTableExtensions, LuaStringExtensions) | `wow_api_search table.create` |
| `Mixin` and `CreateFromMixins` are native functions, not Lua. | verified | API index (FrameScript) | `wow_api_search Mixin` |
| Lua time is metered per second with a burst allowance, separately for normal and restricted states: `GetScriptBucketThrottleLimits()` returns `luaScriptBucketThrottleMaxMsPerSecondNormal`, `...Restricted`, `...MaxMsBurstNormal`, `...Restricted`. | verified (fields) / unverified (values and exact meaning) | FrameScriptDocumentation.lua | print it in game |
| Classic Era 1.15.9 (July 2026) tightened the limit during login; Questie's init coroutines died until it cut total login work. Whether Forever does the same is unknown. | reported / unverified for Forever | Questie #7711, PR #7716 | watch for "script ran too long" at login |
| In-combat "script ran too long" threshold: about 100–250 ms in past reports. | unverified | wowinterface t=45431; WoWUIBugs #395 | |
| The collector is incremental; addons share one Lua state. WoW's pause and step settings are unknown. | verified (shared state) / unverified (settings) | warcraft.wiki.gg collectgarbage | |

## API behavior and traps

Most "reported" rows here come from wowaddons.gg's `agents.md` and its `wow-addon` skill, read 2026-12-02, which collect traps that hit Forever addons.

| Fact | Status | Source | Re-check |
|---|---|---|---|
| Deprecated globals such as `SendChatMessage` and `RaidNotice_AddMessage` are Lua shims in the `Blizzard_Deprecated*` packages. Each file returns early unless the `loadDeprecationFallbacks` CVar is on, so `if SendChatMessage then` quietly does nothing for players who have it off. | verified | Blizzard_DeprecatedChatInfo/Deprecated_ChatInfo.lua:4–10; Blizzard_DeprecatedRaidWarning/Deprecated_RaidWarning.lua:4–10 (UI source synced 2026-09-22) | `wow_ui_grep "NAME\\s*="` with flavor `forever` |
| Replacements change signatures: `RaidWarningUtil.AddMessage(textString, colorInfo, displayTime, messageType)` takes no frame, and `C_Spell.GetSpellInfo` returns one `SpellInfo` table. | verified | RaidWarningUtil.lua:28; `wow_api_search` | `wow_api_search` |
| `Enum.BagIndex.Keyring` is `-1` and `Characterbanktab` is `-2`; Classic code that uses `-2` for the keyring reads a bank tab. | verified | `wow_api_type_search BagIndex` | same |
| With regional unique names (`RegionalUniqueNamesEnabled()`), a character's name is First + Surname with a space (`"Ayk Kim"`). `UnitNameUnmodified("player")` gives the surname as its second return, though the docs name it `unitServer`. | reported | wowaddons.gg; Arbitrage `src/Realm.lua` | `/run print(UnitNameUnmodified("player"))` |
| `UnitFactionGroup`, `UnitName` and `UnitLevel` for `"player"` can return nil at file load on a cold login. | reported | wowaddons.gg. Against it for faction: the AceDB-3.0 bundled with Questie on Forever reads it at file scope and concatenates it (AceDB-3.0.lua:255, 289), so a nil would raise an error at login | print them at file scope after a full client restart |
| `UnitFactionGroup("player")` is ready at `ADDON_LOADED`. | unverified (no failure seen, one account) | Arbitrage's `Database.Init` reads it there and saves an `"Unknown"` market when it's missing; a Forever save covering 2026-11-16 to 2026-12-09 has none | look for `["Unknown"]` under `markets` in `SavedVariables/Arbitrage.lua` |
| `CheckInteractDistance` shows Blizzard's blocked-action dialog in combat, even inside `pcall`. | reported | wowaddons.gg | |
| `C_ChatInfo.InChatMessagingLockdown()` exists and says whether chat restrictions apply. | verified | `wow_api_search` | `wow_api_search` |
| `CHAT_MSG_ADDON` payloads can be secret, though the event docs carry no secret annotation. | reported | wowaddons.gg; `wow_api_event_search` | set `addonChatRestrictionsForced` to 1 |
| `Ambiguate` accepts secret arguments (`secretArguments: AllowedWhenTainted`), so a secret name passes through without an error. What it returns then is unverified. | verified (annotation) | `wow_api_search Ambiguate` | |
| `GetLootSourceInfo(slot)` returns alternating `guid, quantity` pairs; pack `{ GetLootSourceInfo(slot) }` and step by 2. The global exists but has no generated docs. | reported | wowaddons.gg | |
| `C_TaxiMap.GetTaxiNodesForMap` reports undiscovered flight points as reachable; track discovery at `TAXIMAP_OPENED` with `NumTaxiNodes` and `TaxiNodeGetType`. | reported | wowaddons.gg | |
| Turning on `nameplateShowFriends` hides the client's own 3D NPC names and `<roles>` up close, even with friendly nameplates at alpha 0. | reported | wowaddons.gg | |

## UI internals

| Fact | Status | Source | Re-check |
|---|---|---|---|
| `TOOLTIP_UPDATE_TIME = 0.2`; `GameTooltip_OnUpdate` calls the owner's `UpdateTooltip` that often, and bag buttons define it. | verified | SharedConstants.lua:145; GameTooltip.lua; ContainerFrame.lua | `wow_ui_grep TOOLTIP_UPDATE_TIME` |
| Addon tooltip post-calls dispatch through a forbidden attribute-delegate frame with packed arguments. | verified | TooltipDataHandler.lua | `wow_ui_read_file` |
| `CreateObjectPool` and friends are aliases for the secure pools; `CreateUnsecured*Pool` versions exist. | verified | Pools.lua:810–859 | `wow_ui_grep "CreateObjectPool = "` |
| `DataProvider:Insert` sorts and signals a size change per call; `InsertTable` does it once. `CreateIndexRangeDataProvider` is virtual. | verified | DataProvider.lua; IndexRangeDataProvider.lua | `wow_ui_read_file` |
| `CallbackRegistryMixin` dispatches through `secureexecuterange` and `securecallfunction`, with a forbidden attribute frame for inserts; dispatch order follows table iteration, not registration. | verified | CallbackRegistry.lua | `wow_ui_read_file` |
| `C_AddOnProfiler` is always on; `MeasureCall` returns `elapsedMilliseconds`, `elapsedTicks`, `allocatedBytes`, `deallocatedBytes`. | verified | AddOnProfilerDocumentation.lua | `wow_api_search` |
| Profiler time is charged to the addon that created the frame or timer; mouse scripts aren't profiled. | reported | warcraft.wiki.gg API_C_AddOnProfiler.GetAddOnMetric; MiliUI notes | |
| Blizzard checks addon performance every 10 s out of combat and can offer to disable an addon. | verified | Blizzard_AddOnPerformance | `wow_ui_grep CheckForPerformanceMessage` |

## Auction house

| Fact | Status | Source | Re-check |
|---|---|---|---|
| `ReplicateItems`, `GetReplicateItemInfo` (18 returns; itemID 17th, hasAllInfo 18th), `REPLICATE_ITEM_LIST_UPDATE`, and the `AUCTION_HOUSE_THROTTLED_*` events exist on Forever. | verified | AuctionHouseDocumentation.lua | `wow_api_search` |
| Blizzard's own Forever UI never calls `ReplicateItems`. | verified | grep | `wow_ui_grep ReplicateItems` |
| A full scan returns about 85k–240k auctions on Forever. | reported | AuctionDB Scan.lua; AuctionDB #83 | |
| `ReplicateItems` is throttled to once per 15 minutes; account-wide (wiki) or per client session (AuctionDB). | unverified (scope) | warcraft.wiki.gg; AuctionDB Scan.lua | |
| About 20% of replicate rows lack a link at read time; commodity quantities run 8–20% low on Forever. | reported | AuctionDB Scan.lua comments | |
| `SendSearchQuery` is limited to about 100 calls a minute. | verified | AuctionHouseDocumentation.lua | |

## SavedVariables and data files

| Fact | Status | Source | Re-check |
|---|---|---|---|
| A function, and so a SavedVariables file, fails to load past 262,143 unique constants ("constant table overflow"). | verified | Lua 5.1 source; reproduced; Meorawr in WoWUIBugs #241 | `luac -p -l` |
| After such a failure, the next save overwrites the file and its `.bak`. | reported | AuctionDB #80, #83; WoWUIBugs #241 | |
| A 60 KB binary string in SavedVariables came back empty on Forever; Auctionator stores CBOR there. | unverified (conflicting) | Wafhi3n wow-forever-api notes; Auctionator Variables/Main.lua | store printable text until settled |
| `SAVED_VARIABLES_TOO_LARGE` exists on Forever. | verified | API index | `wow_api_event_search` |

## Tools

| Fact | Status | Source |
|---|---|---|
| `wow_lua_lint` reports FrameXML Lua globals (`CreateScrollBoxListLinearView`, `CreateIndexRangeDataProvider`, `CreateDataProvider`, `HandleModifiedItemClick`) as unknown, though they exist. | verified | lint run vs `wow_ui_grep` |
| `wow_lua_lint`'s `onupdate-string-alloc` fires on every `SetScript("OnUpdate", ...)` line, including `SetScript("OnUpdate", nil)`. | verified | lint run |
| The `wow` MCP server's UI source can lag the live client; its answers carry a sync-age warning. | verified | `wow_api_stats`, `wow_data_status` |
| `wow_api_search` and `wow_api_diff` read the C API docs, so they report deprecated Lua shims as absent (`wow_api_diff SendChatMessage`: NOT AVAILABLE on every client; `wow_api_search RaidNotice_AddMessage`: no match). Grep `Blizzard_Deprecated*` with `wow_ui_grep` to find what replaced a name. | verified | `wow_api_search` and `wow_api_diff` vs `wow_ui_grep`, 2026-12-02 |
| `https://wowaddons.gg/forever-api?q=NAME` says whether a name is in Forever, deprecated (with its replacement) or absent; `https://wowaddons.gg/forever-api/NAME.md` gives the documented signature. A second opinion when the `wow` MCP server is stale; on 2026-12-02 it listed build 1.60.1.70959. | verified (`?q=SendChatMessage`) / reported (`.md` pages) | fetched 2026-12-02; wowaddons.gg `agents.md` |

## Adding a fact

Add a row with the claim, its status, the source (URL, file and line, or how you reproduced it), and how to re-check it. If you checked it on a different date or client build than the one above, put that in the source. When a fact turns out wrong, fix it here and in any file that relied on it.
