# Blizzard frameworks and common libraries

How the Mainline UI expects addons to do common things. Paths are under `Interface/AddOns/` in Blizzard's UI source; read them with the `wow` MCP server's `wow_ui_read_file`, find more with `wow_ui_grep`, `wow_ui_mixin_search`, and `wow_ui_template_search`. Signatures change between patches; check with `wow_api_search` before relying on one.

## Events

`Blizzard_SharedXML/EventUtil.lua`:

- `EventUtil.ContinueOnAddOnLoaded(addOnName, fn)`: runs `fn` now if the addon is loaded, otherwise once when it loads. Use it to attach to Blizzard's load-on-demand UI (`Blizzard_AuctionHouseUI`, `Blizzard_Professions`) or another addon, instead of a hand-registered `ADDON_LOADED` that's never unregistered.
- `EventUtil.ContinueOnPlayerLogin(fn)`: now if logged in, otherwise on `PLAYER_LOGIN`.
- `EventUtil.RegisterOnceFrameEventAndCallback(event, fn, ...)`: one-shot; optional arguments must match the payload.
- `EventUtil.ContinueAfterAllEvents(fn, ...)`: waits for several events.

`Blizzard_SharedXMLBase/FrameUtil.lua`: `FrameUtil.RegisterFrameForEvents(frame, events)` and `UnregisterFrameForEvents` register a list at once. Blizzard's Auction House frames call them from `OnShow` and `OnHide`.

Dispatch through a table keyed by event name. Call handlers without relying on `self`, so the same handlers work with any frame and with test fakes that pass `nil` as the frame:

```lua
frame:SetScript("OnEvent", function(_, event, ...)
  handlers[event](...)
end)
```

## Mixins

- `Mixin(object, ...)` copies every key of each mixin onto `object` and returns it. `CreateFromMixins(...)` does the same into a new table. Both are native on Mainline.
- `CreateAndInitFromMixin(mixin, ...)` creates the object and calls its `Init(...)`.
- Methods are **copied**, not inherited: changing the mixin table later doesn't change objects already built from it. Compose with `CreateFromMixins(BaseMixin, ExtraMixin)`.
- For frames: `local row = CreateFrame("Button", nil, parent, "BlizzardTemplate")`, then `Mixin(row, ns.RowMixin)` and `row:Init(...)`. Set scripts once, after mixing in: `row:SetScript("OnClick", row.OnClick)`.
- State lives on the object. Prefix fields you don't want other code to touch with an underscore or keep them in a private table keyed by the object, but don't rebuild closures per instance just for privacy.
- Annotate as `---@class MyAddonRow : Button` with its fields, and `---@class MyAddonRowMixin` for the methods.
- Specs running outside the game need a shim, since the real functions are native:

```lua
function Mixin(object, ...)
  for index = 1, select("#", ...) do
    for key, value in pairs((select(index, ...))) do
      object[key] = value
    end
  end
  return object
end

function CreateFromMixins(...)
  return Mixin({}, ...)
end
```

## Callback registries (your own events)

Use one when a data module needs to tell UI modules something changed. It replaces direct calls from data modules into UI modules, which couple them and drift out of sync as more listeners appear.

**CallbackHandler-1.0** (Ace3 family, plain Lua, used by LibDataBroker, LibDBIcon and most libraries):

```lua
-- Events.lua
local addonName, ns = ...
ns.Events = {}
local registry = LibStub("CallbackHandler-1.0"):New(ns.Events)

-- Fires a named event to every listener.
function ns.Events.Fire(event, ...)
  registry:Fire(event, ...)
end

-- A listener, in another module:
ns.Events.RegisterCallback(ns.OpportunityPanel, "PricesChanged", function(event, reason)
  ns.OpportunityPanel.Refresh()
end)
```

- `RegisterCallback(owner, event, fn)` calls `fn(event, ...)`. With a method name instead, `RegisterCallback(owner, event, "Method")` calls `owner:Method(event, ...)`.
- One callback per owner per event; registering again replaces it. `UnregisterCallback(owner, event)` and `UnregisterAllCallbacks(owner)` remove them.
- Each callback runs through `securecallfunction`, so one listener's error is reported and the rest still run.
- Dispatch order follows table iteration, not registration order. If order matters, it's one listener calling the others, not an event.
- Outside the game it needs `LibStub` and a `securecallfunction` shim. In specs, make the shim call straight through so errors fail the spec: `securecallfunction = function(fn, ...) return fn(...) end`.

**CallbackRegistryMixin** (`Blizzard_SharedXMLBase/CallbackRegistry.lua`) is Blizzard's version: `CreateFromMixins(CallbackRegistryMixin)`, `:OnLoad()`, `:GenerateCallbackEvents({ "PricesChanged" })`, `:RegisterCallback(event, fn, owner)`, `:TriggerEvent(event, ...)`. Firing an undeclared event errors, which catches typos. It depends on a forbidden frame's attribute handling and several Blizzard helpers, so specs outside the game would need a fake of the whole thing. Prefer it only where specs don't run it.

Name events after what happened (`PricesChanged`, `ScanFinished`), not after who should react.

## Pools

`Blizzard_SharedXMLBase/Pools.lua`:

- `CreateFramePool(frameType, parent, template, resetFunc)`, `CreateObjectPool(createFunc, resetFunc)`, `CreateTexturePool`, `CreateFontStringPool`. On Mainline these are aliases of the secure pool implementations; `CreateUnsecured*Pool` versions are plain tables.
- `pool:Acquire()` returns the object and whether it's new; `pool:Release(object)`, `pool:ReleaseAll()`, `pool:EnumerateActive()`.
- Always pass a reset function that clears what users set: text, anchors, scripts, shown state.

## ScrollBox lists

```lua
local scrollBox = CreateFrame("Frame", nil, parent, "WowScrollBoxList")
local scrollBar = CreateFrame("EventFrame", nil, parent, "MinimalScrollBar")
local view = CreateScrollBoxListLinearView()
view:SetElementExtent(20)
view:SetElementInitializer("MyAddonRowTemplate", function(row, elementData)
  row:Init(elementData)
end)
ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants.RetainScrollPosition)
```

- Rows are recycled. The initializer, or the row's `Init`, sets every field every time, including hiding what this element doesn't show.
- `SetElementInitializer(template, fn)` takes a template name (XML virtual template) or a frame type such as `"Button"`; `SetElementFactory` picks a template per element.
- For large or frequently re-sorted lists, keep your own sorted array and pass `CreateIndexRangeDataProvider(#rows)`; the initializer receives an index. See the performance skill for costs.
- To decorate Blizzard's own lists, use `ScrollUtil.AddInitializedFrameCallback(scrollBox, fn, owner)` rather than hooking their initializers.
- Listen for scrolling with `scrollBox:RegisterCallback(ScrollBoxListMixin.Event.OnScroll, fn, owner)`.

## Settings

`Blizzard_Settings_Shared/Blizzard_Settings.lua`. The API was reworked in 10.0 and changed again in 11.0.2; ignore older tutorials.

```lua
local category = Settings.RegisterVerticalLayoutCategory("MyAddon")
local setting = Settings.RegisterProxySetting(category, "MYADDON_SHOW_VENDOR", Settings.VarType.Boolean,
  "Show Vendor", true, ns.Config.GetShowVendor, ns.Config.SetShowVendor)
Settings.CreateCheckbox(category, setting, "Adds the vendor price to item tooltips.")
Settings.RegisterAddOnCategory(category)
```

- `RegisterProxySetting` routes reads and writes through your config module, so validation, defaults and migrations stay in one place.
- `RegisterAddOnSetting` binds a saved table directly; register it only after `ADDON_LOADED`, when that table is the real saved one.
- Open with `Settings.OpenToCategory(category:GetID())`.

## Menus

`Blizzard_Menu`:

- Context menu: `MenuUtil.CreateContextMenu(owner, function(owner, rootDescription) ... end)`.
- Dropdown: `CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")` then `dropdown:SetupMenu(generator)`.
- Build entries with `rootDescription:CreateButton`, `CreateCheckbox`, `CreateRadio`, `CreateTitle`, `CreateDivider`.
- Add to Blizzard's menus with `Menu.ModifyMenu(tag, function(owner, rootDescription, contextData) ... end)`.
- `UIDropDownMenu` is deprecated, ships no compatibility shims, and has a history of tainting Blizzard UI. Don't use it.

## Addon compartment

TOC directives: `## AddonCompartmentFunc: MyAddon_OnAddonCompartmentClick`, `## AddonCompartmentFuncOnEnter`, `## AddonCompartmentFuncOnLeave`, `## IconTexture` or `## IconAtlas`. The function must be a global. For load-on-demand addons Blizzard loads the addon on click.

## Item and spell data

`Blizzard_ObjectAPI/Mainline/Item.lua`, `ContinuableContainer.lua`:

- `Item:CreateFromItemID(itemID)` (errors unless given a number), `Item:CreateFromItemLink(link)`.
- `item:ContinueOnItemLoad(fn)` runs now if cached, else when loaded. `item:ContinueWithCancelOnItemLoad(fn)` returns a cancel function; cancel when the row is recycled or the frame hides.
- For several items: `local container = ContinuableContainer:Create()`, `container:AddContinuable(item)`, `container:ContinueOnLoad(fn)`.
- Dedupe by item ID and cache results; each call allocates.

## Tooltips

- Add lines with `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)`. `fn(tooltip, data)` runs after Blizzard builds the lines; `data.id` holds the type's ID.
- `TooltipUtil.GetDisplayedItem(tooltip)` returns the name, link and ID of the item shown.
- Post-calls run often; see the performance skill.

## Small utilities

- `RunNextFrame(fn)`: `C_Timer.After(0, fn)`.
- `CallErrorHandler(...)`: reports through `geterrorhandler()` with the right stack level; pairs with `xpcall`.
- `CopyTable(t)`, `tInvert(t)`, `tContains(t, v)`, `wipe(t)`.
- `CreateAtlasMarkup(atlas, width, height)` and `C_CurrencyInfo.GetCoinTextureString(copper)` for inline icons and money.
- Look up art with `wow_atlas_search` and `wow_file_search`; prefer atlases to texture paths.

## XML or Lua

Blizzard declares layout in XML with `mixin=` and `inherits=`. For an addon tested with Busted, pure Lua is simpler: `CreateFrame` with Blizzard's virtual templates, then `Mixin` your methods. XML needs global names, can't be loaded by specs, and the client silently ignores what it doesn't understand (validate with `wow_xml_validate` if you use it).
