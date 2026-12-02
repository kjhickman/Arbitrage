# Testing addon code outside the game

Busted specs running under plain Lua 5.1 catch most logic and wiring bugs before they reach the client. They can't prove taint safety, combat behavior, layout, real event timing, or server responses; say so when a change depends on those.

## Loading addon files

Load each file the way the client does: as a chunk called with the addon name and the shared namespace table.

```lua
local ns = {}
assert(loadfile("src/Pricing.lua"), "loads Pricing.lua")("MyAddon", ns)
```

- Use `loadfile` or `dofile`, never `require`; addon files aren't modules and the client has no `require`.
- Load dependencies first, in TOC order, or stub the modules the file under test calls.
- Run each file in a sandbox environment (`setfenv(chunk, environment)` with `__index = _G`) so fakes and globals a spec sets don't leak between specs. Build a fresh environment and namespace in `before_each`.

## Faking the game

- Fake only what the code under test touches. Leave every other WoW global nil, so code that starts using a new API fails loudly instead of quietly getting a stub.
- A shared harness for UI-heavy specs is fine when many specs need the same fakes. Keep fakes faithful where behavior depends on them (scripts fire only on real show and hide changes; `IsVisible` checks parents) and no-ops elsewhere.
- Native helpers need small shims: `Mixin`, `CreateFromMixins`, `securecallfunction` (call straight through, so errors fail the spec), `wipe`, `strsplit`, `strtrim`.
- Fake time explicitly: a controllable `GetTime`, `time`, and `debugprofilestop`, and a timer queue that a spec advances a frame at a time.
- Fire events through the same path the client does: the frame's `OnEvent` script with the event name and payload in the documented order (check with `wow_api_event_search`).

## What to test

- Pure logic: pricing, planning, parsing, aggregation, sorting rules.
- SavedVariables: defaults, validation of bad values, and each migration from a fixture of the old shape.
- Wiring: the right handler runs for an event, window events register on open and unregister on close, hooks install once.
- Registration calls: what was passed to `Settings`, `Menu`, `TooltipDataProcessor`.
- What a list shows: the rows handed to the data provider, their order, and what a search or filter leaves.
- Performance contracts, as counts: API calls per event, sorts per refresh, frames a budgeted job takes, in-flight caps, data-provider resets. See the performance skill's measuring reference.

Leave to in-game testing: taint and combat lockdown, layout and rendering, ScrollBox recycling visuals, real throttling and server timing, async item loads against a real cache.

## Writing specs

- Name each spec as a sentence about behavior a player or caller would notice: `it("prices gear by item ID when its link never arrives")`.
- Assertions carry a message saying what they protect: `assert(ns.Keys.NeedsLink(123), "gear needs its link")`.
- Don't restate the implementation: a spec that mirrors the code line by line breaks on every refactor and catches nothing.
- Before a refactor, add specs that pin the current behavior. They pass unchanged afterwards.

## Checks besides specs

- luacheck with `std = "lua51"`, an explicit list of read-only WoW globals, and per-file writable globals. A new WoW API means a new entry.
- StyLua with `syntax = "Lua51"`.
- wowlua-ls (`wowlua_ls check`) with the target flavor finds wrong-flavor APIs, nil access, and secret-value misuse that luacheck can't.
- `wow_lua_lint`, `wow_toc_validate` and `wow_xml_validate` from the `wow` MCP server, with the false positives noted in the performance skill.
