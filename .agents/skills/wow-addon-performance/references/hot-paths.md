# Hot paths in the WoW client

Where addon code runs often, what it costs there, and the patterns that keep it cheap. Blizzard source paths are under `Interface/AddOns/` in the client's UI source (Gethe/wow-ui-source, `forever` branch); read them with the `wow` MCP server's `wow_ui_read_file`. Line numbers drift between patches.

## Events

- A handler runs once per firing, and some events fire in bursts:
  - `BAG_UPDATE` fires per bag, several times per item move; `BAG_UPDATE_DELAYED` fires once after.
  - `GET_ITEM_INFO_RECEIVED` and `ITEM_DATA_LOAD_RESULT` fire once per item, thousands of times during a scan or while a long list loads names.
  - `REPLICATE_ITEM_LIST_UPDATE` fires once with the data, then again as item info trickles in.
  - Merchant, trade-skill, and auction events repeat while their windows update.
- Register for what you need, when you need it. Blizzard's own Auction House frames register on show and unregister on hide (`Blizzard_AuctionHouseUI/Shared/Blizzard_AuctionHouseAuctionsFrame.lua`, using `FrameUtil.RegisterFrameForEvents`). Do the same for window-scoped events.
- Use `frame:RegisterUnitEvent(event, unit)` for unit events; the client filters them in C.
- Check payloads before computing: return early when the event isn't about anything you track, such as an item ID not in your requested set.
- Register one of two equivalent events, not both. Two registrations run the handler twice.

### Coalescing a burst

A handler that marks work and flushes once per frame turns N recomputes into one. Keep the flush function defined once; a `C_Timer.After(0, function() ... end)` written inside the handler makes a closure per event.

```lua
local pending = false

local function Flush()
  pending = false
  RebuildIndex()
end

local function OnBagsChanged()
  if not pending then
    pending = true
    C_Timer.After(0, Flush)
  end
end
```

For storms that last seconds (item names loading for a long list), throttle instead: flush at most every 0.25–0.5 s.

## OnUpdate and timers

- An OnUpdate script runs every rendered frame while its frame is shown, up to hundreds of times a second. Hiding the frame, or clearing the script, stops it.
- Set OnUpdate only while there's work: on drag start, when a scan begins, when a queue becomes non-empty. Clear it when the work ends, and on `OnHide`.
- The usual worker shape is a hidden frame that shows itself when work is queued and hides when the queue empties.
- `C_Timer.After(seconds, fn)` is cheap for one-off delays; per Blizzard, the timer heap only does work when a timer is created or fires. For intervals of a few frames, OnUpdate with an elapsed accumulator is cheaper than recreating timers.
- `C_Timer.After` can't be cancelled. To drop a stale callback, compare a token: `local mine = {}; token = mine; C_Timer.After(2, function() if token == mine then ... end end)`. `C_Timer.NewTimer` and `NewTicker` return handles with `:Cancel()`.
- `RunNextFrame(fn)` is `C_Timer.After(0, fn)`.
- `GetTime()` is cached once per frame. Use `debugprofilestop()` (milliseconds, high precision) for budgets and timing within a frame.

## Tooltips

- `TOOLTIP_UPDATE_TIME = 0.2` (`Blizzard_SharedXML/SharedConstants.lua`). `GameTooltip_OnUpdate` calls the owner's `UpdateTooltip` every 0.2 s (`Blizzard_GameTooltip/Mainline/GameTooltip.lua`). Bag item buttons define `UpdateTooltip` (`Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua`), which calls `SetBagItem` again.
- So an item post-call from `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)` runs about 5 times a second while a bag item is hovered. It also runs on `TOOLTIP_DATA_UPDATE` rebuilds, for comparison and shopping tooltips, and for every addon's tooltips.
- Addon post-calls are dispatched through a forbidden frame with packed arguments (`Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua`), so each call already has a fixed overhead before your code runs.

Rules for a tooltip post-call:

- Return early for tooltips you don't handle, before any work.
- On a cache hit: no table or closure creation, no link parsing, no `GetItemInfo`, no loops over recipes or characters, no `string.format`.
- Memoize per item (integer item ID, or the link only when variants matter) with a data version stamp. Bump the version when prices, settings, or recipes change instead of wiping the cache table.
- Compute each value once per tooltip. If two lines need the same price or plan, compute it once and pass it to both.
- Don't define `UpdateTooltip` on your own frames unless the tooltip's content changes while hovered.

```lua
local version, cache = 0, {}

function Tooltip.Invalidate()
  version = version + 1
end

local function OnItemTooltip(tooltip, data)
  if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
    return
  end
  local itemID = data and data.id
  if not itemID then
    return
  end
  local entry = cache[itemID]
  if not entry or entry.version ~= version then
    entry = BuildLines(itemID) -- all lookups, formatting and planning happen here, once per change
    entry.version = version
    cache[itemID] = entry
  end
  for index = 1, #entry do
    tooltip:AddDoubleLine(entry[index].left, entry[index].right)
  end
end
```

Whether `data.id` is always the item ID for Item tooltips is partly verified; use `TooltipUtil.GetDisplayedItem(tooltip)` when you need the full link.

## ScrollBox and data providers

What Blizzard's code does (`Blizzard_SharedXML/DataProvider.lua`, `Blizzard_SharedXML/Shared/Scroll/`):

- `DataProvider:Insert(...)` fires `OnInsert` per element, then `OnSizeChanged`, then a full `Sort()` when a comparator is set. The view answers with a synchronous `FullUpdate`. **Inserting one row at a time is N sorts and N full updates.**
- `InsertTable` and `CreateDataProvider(tbl)` fire once for the whole batch.
- `Remove` is `tIndexOf` plus `table.remove`, linear per element. `Flush` fires `OnRemove` per element.
- `SetSortComparator(cmp)` sorts immediately unless you pass `skipSort`.
- Each full update recalculates extents. With `SetElementExtentCalculator`, the calculator runs for every element on every change. With uniform rows, `view:SetElementExtent(height)` makes it constant time.
- `scrollBox:SetDataProvider(new)` re-initializes every visible row and resets the scroll position unless you pass `ScrollBoxConstants.RetainScrollPosition`.
- Changing element data in place doesn't re-run initializers. `scrollBox:ReinitializeFrames()` re-runs them for visible rows only.
- `CreateIndexRangeDataProvider(n)` is virtual: elements are indexes, and the view inspects one element for its template. Blizzard wrote it for ranges of tens of thousands. With your own sorted array plus an index-range provider, a list costs the same however many items it holds.

Patterns:

- Keep your own array. Sort it once per data or sort-column change, then hand the view a provider. Filtering an already-sorted array keeps its order, so filters and searches don't need a re-sort.
- Skip the update when the shown list didn't change.
- Initializers set prebuilt text and textures and nothing else: no API calls, no formatting, no `SetScript` with a new closure. Set scripts once, when the row frame is first created.
- Rows are recycled, so an initializer must set every field it might have set for a previous element, including hiding what this element doesn't show.
- A hidden list doesn't refresh; it marks itself dirty and refreshes in `OnShow`.

## Frames and pools

- Frames, textures and font strings are never garbage collected. Creating them per refresh leaks memory and slows the UI over a session.
- Create once, or pool. On Mainline, `CreateObjectPool`, `CreateFramePool`, `CreateTexturePool`, and `CreateFontStringPool` are aliases for the secure pool implementations (`Blizzard_SharedXMLBase/Pools.lua`). Plain-table versions exist as `CreateUnsecuredObjectPool`, `CreateUnsecuredFramePool`, and so on. The overhead difference is unmeasured; it matters only if you acquire and release every frame.
- Give pools a reset function that clears what an acquirer sets: text, anchors, scripts, shown state.
- Build UI lazily: create a window on first open, a column's cells the first time the column shows.

## Item data

- `C_Item.GetItemInfo` returns nil for items the client hasn't cached, and asking requests a load. That call is how loads get triggered, so don't call it speculatively for thousands of items.
- `C_Item.IsItemDataCachedByID(id)` checks without requesting.
- `C_Item.GetItemInfoInstant` answers class, subclass, icon and equip location from client data without a server round trip.
- `Item:CreateFromItemID(id):ContinueOnItemLoad(fn)` goes through one global listener that requests each ID once, but every call allocates an item object and your closure. Don't call it per row per refresh, or per auction; dedupe by item ID and cache the result.
- Request names only for visible rows, in batches per frame, with a cap on how many are in flight.

## Hooks

- `hooksecurefunc` is permanent until reload and adds a call to every invocation of the hooked function. Hooking a hot Blizzard function taxes every caller, including Blizzard's own.
- Prefer events, `TooltipDataProcessor`, `Menu.ModifyMenu`, `ScrollUtil.AddInitializedFrameCallback`, or `HookScript` on one frame over hooking global functions.
- Install each hook once, at load. Installing hooks inside handlers stacks them and can overflow the C stack.

## Layout and API calls

- `SetPoint` and size setters queue layout; reading geometry (`GetWidth`, `GetStringWidth`, `GetRect`) may force it to resolve. Write all positions, then read once, rather than interleaving them in a loop. (Measured only on old clients; treat the magnitude as unverified for Mainline.)
- Skip `SetText`, `SetTexture`, and `Show` when the value hasn't changed, in code that runs per frame or per row.
- Every API call crosses into C. Call once per event or per scan and keep the results, rather than calling inside inner loops.
