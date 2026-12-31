# Taint, restricted APIs, and secret values

Primary references: warcraft.wiki.gg "Secure Execution and Tainting", "Secret Values", `API_hooksecurefunc`; Blizzard's "Combat Philosophy and Addon Disarmament in Midnight". Verify specifics against the client with the `wow` MCP server; restrictions tighten between patches.

## How taint works

- Blizzard's code and data start secure. Addon code, addon data, and addon SavedVariables are tainted.
- Executing or reading anything tainted taints the current execution path. Values written while tainted, globals included, stay tainted until reload.
- Protected functions (casting, targeting, moving or showing secure frames in combat, Auction House purchases and posts) refuse to run on a tainted path. The client fires `ADDON_ACTION_BLOCKED` or `ADDON_ACTION_FORBIDDEN` and blames an addon, not always the right one.
- The usual cause is an addon writing something Blizzard's secure code later reads: a global, a field on a Blizzard frame, an entry in a Blizzard table.

## Rules

- Declare everything `local` or put it in the addon namespace. A missing `local` creates a global; luacheck's undefined-global warnings (111–113) catch it, so keep them on.
- Never assign to Blizzard globals, functions, frames, mixins, or tables, and never replace a Blizzard method on a frame.
- Fields you add to Blizzard frames for your own bookkeeping carry your addon's prefix and are never read by Blizzard code.
- Don't parent or anchor your frames to Blizzard's protected or private frames (aura containers, action buttons, unit frames).

## Extending Blizzard UI safely

- `hooksecurefunc([table,] "name", fn)` runs `fn` after the original with the same arguments. It's post-only, return values are ignored, and it can't be removed. It replaces the function reference, so XML handlers bound to the old reference won't see the hook; hook what they call, or use `HookScript`. Since 11.0 some names (`pairs`, `next`, `type`, `pcall`, `securecallfunction`, `wipe` and others) can't be hooked.
- `frame:HookScript("OnShow", fn)` post-hooks a script handler on one frame.
- `TooltipDataProcessor.AddTooltipPostCall(type, fn)` adds tooltip lines.
- `Menu.ModifyMenu(tag, fn)` adds menu entries.
- `ScrollUtil.AddInitializedFrameCallback(scrollBox, fn, owner)` decorates rows of Blizzard's lists.
- `EventRegistry:RegisterCallback(event, fn, owner)` listens to Blizzard's UI events.
- Install each hook once, at load or when the target loads (`EventUtil.ContinueOnAddOnLoaded`). Hooks installed in handlers stack up.
- Before hooking another addon's function or table, check its shape (the function exists, the table has the method) and skip quietly if it doesn't, so its next version doesn't break yours.

## Combat lockdown

- `InCombatLockdown()` turns true after `PLAYER_REGEN_DISABLED` fires and false before `PLAYER_REGEN_ENABLED`.
- In combat you can't create secure frames, change their attributes, or `Show`, `Hide`, `SetPoint`, or resize protected frames and frames anchored to them.
- Check, queue the work, and run it on `PLAYER_REGEN_ENABLED`.
- `CheckInteractDistance` is reported to show Blizzard's blocked-action dialog in combat, even inside `pcall`. Check `InCombatLockdown()` before calling it.
- If a protected frame is movable, stop any drag on `PLAYER_REGEN_DISABLED`, and in `OnDragStop` call `StopMovingOrSizing` only behind a moving flag and `InCombatLockdown()`. Plain frames can be dragged in combat.
- Heavy background work should pause in combat too, since combat has stricter script limits.

## Restricted APIs

- Some functions need a hardware event: they work only when called, directly or through your code, from a click or key press handler. On the Auction House that includes `C_AuctionHouse.StartCommoditiesPurchase`, `PlaceBid`, `PostItem`, `PostCommodity`, and `CancelAuction`. They can't be called from timers, events, or `/run`, and can't be looped: one action per click.
- `C_AuctionHouse.SendSearchQuery` is limited to about 100 calls a minute.
- Chat sends are restricted too: check `C_ChatInfo.InChatMessagingLockdown()` before `C_ChatInfo.SendChatMessage`.
- Check a function's `HasRestrictions` and `SecretArguments` in the generated API docs (`wow_api_search` shows them) before automating it.

## Dialogs and dropdowns

- `StaticPopupDialogs` is a Blizzard table shared with secure flows. Ace3 spent years on popup taint fixes before replacing StaticPopup with its own frame. Prefer your own confirmation frame. If you use StaticPopup, add one uniquely prefixed key, once, and never change Blizzard's entries.
- `UIDropDownMenu` tainted Blizzard UI through several paths and is deprecated. Use `MenuUtil` and `DropdownButton`.

## Calling code you don't trust, and reporting errors

- `securecallfunction(fn, ...)` calls across a taint barrier: taint and errors inside don't propagate back; errors go to the error handler.
- `xpcall(fn, CallErrorHandler, ...)` reports an error through the installed handler (BugSack or Blizzard's) and lets your loop continue.
- `geterrorhandler()(message)` reports without stopping.
- Don't `pcall` and discard the error: a silent failure is a bug report nobody can file. Use `pcall` only when failure is an expected result, such as registering an event the client might not have, or calling an optional addon's API.
- A coroutine's error doesn't reach the error handler by itself: check `coroutine.resume`'s result and report it.

## Secret values (Midnight rules, active on Forever)

Some APIs return secret values to tainted code. Addons can hold and display them but not inspect them. Breaking a rule raises an error immediately.

| Allowed with a secret | Errors |
|---|---|
| Storing it in locals, upvalues, table values | Arithmetic |
| Passing it to Lua functions | Comparisons, including boolean tests on secret booleans |
| Passing it to widget setters that accept secrets (`StatusBar:SetValue`, `FontString:SetText`) | `#` |
| `..`, `string.format`, `string.join` with secret strings or numbers (the result is secret) | Using it as a table key, or indexing it |
| `type(secret)` | `tonumber` on a secret string; most `string.*` functions |

- Helpers: `issecretvalue(v)`, `hasanysecretvalues(...)`, `canaccessvalue(v)`, `scrubsecretvalues(...)` (secrets become nil).
- `C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat)` and the `ADDON_RESTRICTION_STATE_CHANGED` event tell you when restrictions apply (combat, encounters, challenge mode, PvP matches, instances, chat).
- Values that can be secret: combat, unit, aura and cooldown data; chat messages in instances; frame geometry anchored to something that received a secret. Passing a secret to a widget can make that widget's getters return secrets, and that spreads to frames anchored to it.
- Market, item, and trade-skill APIs carry no secret annotations on Forever, so a crafting or auction addon rarely meets secrets. Guard anything that reads unit, combat or chat data.
- `CHAT_MSG_ADDON` payloads are reported to be secret under chat restrictions, though the event docs don't mark them. `Ambiguate` is documented to accept secret arguments, so a secret sender gets through it without an error; check with `issecretvalue` before comparing a name or using it as a key.
- When a value you'd show or act on is secret, skip the update and keep the last state. Treating "secret" as "missing" raises false alarms, such as a "buff missing" warning for a buff the player has.
- Test by setting `addonCombatRestrictionsForced`, `addonEncounterRestrictionsForced`, `addonMapRestrictionsForced`, or `addonChatRestrictionsForced` to 1 (they reset on restart).

```lua
local function HealthPercent(unit)
  local current, maximum = UnitHealth(unit), UnitHealthMax(unit)
  if issecretvalue(current) or issecretvalue(maximum) or maximum == 0 then
    return nil
  end
  return current / maximum * 100
end
```

## Debugging taint

- `/console taintLog 1` logs blocked actions; 2 adds global reads and writes. The log is `Logs/taint.log`.
- `issecurevariable([table,] key)` returns whether a field is secure and which addon tainted it.
- Reproduce with only your addon enabled before blaming it, or before clearing it.
