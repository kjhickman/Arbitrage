---
name: wow-addon-style
description: Idiomatic, maintainable World of Warcraft addon Lua for the Mainline-family clients (Retail, WoW Forever). Use when adding or restructuring addon modules, frames, events, settings, menus, hooks, or SavedVariables; when planning or reviewing a refactor of addon code; or when checking addon code for taint safety, testability, and readability.
---

# WoW addon style

Rules for addon Lua that reads like the rest of the WoW ecosystem, stays safe around Blizzard's secure code, and can be tested outside the game. For anything that runs often or handles large data, also load the `wow-addon-performance` skill.

Before applying anything here, read the project's conventions file if it has one (AGENTS.md says where). Where the project has settled a question differently, follow the project; where it says existing code is mid-migration, follow it for new code and leave old code alone unless the task is that migration.

## Structure

- Every file starts with the addon namespace: `local addonName, ns = ...`. Share code through `ns`, never through globals.
- The only globals are what the client requires: SavedVariables, `SLASH_*` and `SlashCmdList` entries, `BINDING_*` names, the addon compartment function, names XML refers to, and at most one public API table. Prefix all of them with the addon's name.
- One module per file, named after the file: `Pricing.lua` defines `ns.Pricing`. Public functions go on the module table; helpers are `local function`.
- File scope only defines things: tables, functions, constants. Do work (reading SavedVariables, calling game APIs, creating frames, registering events) from init functions called on `ADDON_LOADED` or later.
- TOC order is an interface. A file may capture another module's functions at file scope only if that file loads earlier; otherwise look them up at call time. Every new, moved, or deleted file updates the TOC.
- Dependencies point one way: UI → game adapters → pure logic. Pure logic takes data as arguments and doesn't call `C_*`, `CreateFrame`, or the clock, so it can be tested and reused.

## Events

- Keep handlers in a table keyed by event name, and dispatch through it. The handler names match the events exactly, and an unhandled registration fails loudly instead of being silently ignored.

```lua
local handlers = {}

function handlers.ADDON_LOADED(name)
  if name == addonName then
    ns.Config.Init()
  end
end

function handlers.AUCTION_HOUSE_SHOW()
  ns.Panel.Attach()
end

local frame = CreateFrame("Frame")
frame:SetScript("OnEvent", function(_, event, ...)
  handlers[event](...)
end)
for event in pairs(handlers) do
  frame:RegisterEvent(event)
end
```

- Register window-scoped events when the window opens and unregister when it closes. Unregister one-shot events after they fire.
- Use `EventUtil.ContinueOnAddOnLoaded(name, fn)` to wait for another addon (including Blizzard's load-on-demand UI), and `EventUtil.ContinueOnPlayerLogin(fn)` for login. They run at once if the moment has passed.
- Init order: `ADDON_LOADED` for your addon (SavedVariables are readable), then `PLAYER_LOGIN` (once per login or reload), then `PLAYER_ENTERING_WORLD` (every loading screen). Don't read player facts such as faction, name and level at file scope, where a cold login is reported to return nil; read them in your `ADDON_LOADED` handler or later.
- Check an event's payload with `wow_api_event_search` before writing its handler.

## Frames and UI

- Build new components as mixins: a table of methods applied with `Mixin(frame, ns.ThingMixin)` or `CreateFromMixins`, with an `Init` that sets every field. Inherit Blizzard's virtual templates by name rather than drawing standard widgets yourself.
- Lists use ScrollBox with a data provider and an element initializer that sets every field on every call; rows are recycled.
- Repeated widgets come from pools with a reset function. Frames are never freed.
- Settings go through the Settings API (`Settings.RegisterVerticalLayoutCategory`, `Settings.RegisterProxySetting` routed through the config module). Menus use `MenuUtil` and `DropdownButton:SetupMenu`; extend Blizzard's menus with `Menu.ModifyMenu`. Never use `UIDropDownMenu`.
- Async item data goes through `Item:CreateFromItemID(id):ContinueOnItemLoad(fn)` (or `ContinueWithCancelOnItemLoad`, cancelled when the row is recycled), deduped per item.
- Notifications between your own modules ("prices changed") go through one named event on a callback registry, not direct calls from data modules into UI modules. CallbackHandler-1.0 is plain Lua and runs under Busted unchanged; Blizzard's `CallbackRegistryMixin` is fine if specs don't need to run it.
- Fields you add to frames you don't own carry your addon's prefix.
- Never change the player's CVars as a side effect. A CVar write that changes what they see or how the game plays is an opt-in setting, off by default, that says what it changes and how to undo it.

## Data

- Read and bind SavedVariables only after `ADDON_LOADED` for your addon. Never keep a file-scope alias to a SavedVariables table.
- Apply defaults without overwriting an explicit `false`. Give each saved table a version and an ordered list of migrations; each migration has a spec with a fixture of the old shape.
- Never rename a SavedVariables global or stored key without a migration that reads the old one. Saved shapes, absent fields, and `nil` vs `false` are a public interface.
- Save IDs and numbers, not links or display text; don't save what you can recompute.

## Taint and secrets

- Never assign to Blizzard globals, frames, or tables. Extend with `hooksecurefunc`, `frame:HookScript`, `TooltipDataProcessor.AddTooltipPostCall`, `Menu.ModifyMenu`, and `ScrollUtil.AddInitializedFrameCallback`.
- Check `InCombatLockdown()` before touching protected frames or attributes, and defer to `PLAYER_REGEN_ENABLED`.
- Purchases, posts and cancels on the Auction House must run from a click or key press handler.
- On Mainline, combat, unit, aura and in-instance chat values can be secret. Don't do arithmetic, comparisons, `#`, or table keys with a value that might be secret; guard with `issecretvalue`. When a value is secret, skip the update and keep the last state rather than showing a wrong one.
- Report errors through `geterrorhandler()` or `xpcall(fn, CallErrorHandler, ...)`. Never `pcall` and drop the error. `pcall` is right only when failure is an expected answer, such as registering an event the client may not have.

## Code style

- PascalCase for modules, functions (local ones too) and methods; camelCase for locals, fields and saved keys; UPPER_SNAKE for constants and constant lookup sets. Booleans read as `is`, `has`, or `can`.
- Annotate with LuaLS/wowlua-ls syntax: `---@class` for modules, saved shapes, and frames with added fields; `---@param` and `---@return` with names on public functions.
- Comments say why: lifecycle, ownership, a measurement behind a constant, what Blizzard source you checked. Don't restate the code. Give tuning constants their units.
- Words players see come from one strings module, or Blizzard's GlobalStrings for common words (`CANCEL`, `OKAY`). Chat goes through one print helper with the addon's prefix.
- Argument errors blame the caller: `error("Usage: Pricing.Get(itemID)", 2)`. Internal invariants use `assert`.
- Prefer a clear local branch to a new abstraction unless the abstraction removes a real repeated decision, repeated lookup, or invalid state.
- Every WoW global you use is listed in the luacheck config; new written globals get a per-file entry.
- Call the current API. Don't keep a removed or deprecated function behind `if OldFunc then`: deprecated globals are Lua shims that load only while the player's `loadDeprecationFallbacks` CVar is on, so the guard quietly turns the feature off. Read the replacement's signature before switching to it, since arguments and returns change. Feature-test only for an API that a client you support really lacks.

## Refactoring

1. Pin current behavior with specs first. After the refactor, the same specs pass unchanged.
2. Keep each commit to one kind of change: behavior, a move or rename, or formatting. A reviewer should be able to read every diff line.
3. Keep the public surface: SavedVariables names and shapes, slash commands, the compartment function, any API other addons call, the TOC metadata.
4. Trace the whole lifecycle of what you touched: creation, update, hide, reload, and the caches and rows built from it.
5. Change style only where you're already changing code. Mid-migration patterns stay until a task migrates them.
6. Check the performance skill's review table for every hot path the diff touches.
7. Finish with the project's checks, `wow_lua_lint` on changed files, and a plain list of the in-game behavior you couldn't verify.

## Reviewing a diff

- [ ] No new globals beyond the allowed kinds; new WoW globals added to the lint config.
- [ ] File scope only defines; work happens in init or handlers. TOC updated, order respected.
- [ ] Pure logic doesn't reach into the game.
- [ ] Events dispatch through a handler table; window events registered on open and unregistered on close.
- [ ] New components are mixins with an `Init` that sets every field; recycled rows reset everything.
- [ ] No writes to Blizzard tables or globals; hooks installed once; protected work checks combat lockdown.
- [ ] No removed or deprecated API behind an `if` guard; no CVar written without the player opting in.
- [ ] SavedVariables shape changes carry a version bump and a migration with a fixture spec.
- [ ] Player-facing words come from the strings module.
- [ ] Errors reach the error handler.
- [ ] Specs cover the behavior that changed; no spec restates the implementation.

## References

| File | Read when |
|---|---|
| [references/blizzard-frameworks.md](references/blizzard-frameworks.md) | Using EventUtil, mixins, callback registries, pools, ScrollBox, Settings, Menu, the addon compartment, Item loading |
| [references/taint-and-secrets.md](references/taint-and-secrets.md) | Hooking Blizzard code, touching protected frames, dialogs, restricted APIs, secret values |
| [references/saved-variables.md](references/saved-variables.md) | Adding, changing, or migrating saved data |
| [references/testing.md](references/testing.md) | Writing specs for addon code outside the game |
