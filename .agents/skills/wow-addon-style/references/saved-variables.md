# SavedVariables

Primary references: warcraft.wiki.gg "Saving variables between game sessions", "AddOn loading process", "TOC format". For size limits and data layout, see the performance skill's data-at-scale reference.

## When they exist

- The TOC lists global names: `## SavedVariables: MYADDON_DATA` (per account) and `## SavedVariablesPerCharacter: MYADDON_CHARACTER` (per character).
- They load after the addon's files run, then `ADDON_LOADED` fires with the addon's name. Before that, the globals hold whatever the files set, and loading replaces it. `## LoadSavedVariablesFirst: 1` loads them before the files.
- They're written on logout, `/reload` and quit, and never during play. `PLAYER_LOGOUT` is the last chance to change what's written. A crash loses changes since the last write.

```lua
-- Wrong: captured at file scope, before loading, so it points at a table that's thrown away
local data = MYADDON_DATA or {}

-- Right: bind after loading, and keep the global and the local the same table
function Config.Init()
  if type(MYADDON_DATA) ~= "table" then
    MYADDON_DATA = {}
  end
  Migrate(MYADDON_DATA)
  ApplyDefaults(MYADDON_DATA, DEFAULTS)
  data = MYADDON_DATA
end
```

## What can be saved

- Strings, numbers, booleans, and tables of them. Functions, frames, and coroutines are dropped.
- Two references to one table come back as two separate copies, and cycles may not survive.
- Values are tainted when read back, so never feed them into secure code.

## Account, character, or keyed tables

- Per-character SavedVariables live in each character's folder and can't be seen from another character.
- One account-wide table keyed by realm and character name makes cross-character features possible (shared recipe books, alts' inventories). It's what AceDB's `realm` and `char` sections do.
- Key realms and characters consistently, by one normalizing function. Forever realms and regions need the same care as Retail's connected realms. On Forever, a character's name can be First + Surname with a space (`"Ayk Kim"`), so never split names on spaces or assume one word (see the performance skill's `references/forever-facts.md`).

## Defaults

```lua
local function ApplyDefaults(saved, defaults)
  for key, value in pairs(defaults) do
    if type(value) == "table" then
      if type(saved[key]) ~= "table" then
        saved[key] = {}
      end
      ApplyDefaults(saved[key], value)
    elseif saved[key] == nil then -- keeps an explicit false
      saved[key] = value
    end
  end
end
```

- Copying defaults in is simple, but writes them into the file, so changing a default later needs a migration for players who already have the old value saved.
- The alternative is reading defaults through a fallback (a metatable or a getter) and never saving them. Then a changed default reaches everyone who never set the value. Pick one and say which in the config module.
- Validate types as you load. A hand-edited or corrupted file shouldn't crash init: replace a wrong-typed value with its default.

## Versions and migrations

- Give each saved table a version number and an ordered list of migrations. Run them before anything reads the data.
- A new key with a default needs no migration. Renaming a key, changing a stored value's meaning or shape, or changing a default that's written to the file does.
- Each migration is a function from version N−1 to N. It must be safe on data that's partly migrated, and it gets a spec with a fixture of the old shape.

```lua
local CURRENT = 3
local MIGRATIONS = {
  [2] = function(saved)
    saved.minProfit, saved.minProfitCopper = saved.minProfitCopper, nil
  end,
  [3] = function(saved)
    saved.history = nil -- recomputed now
  end,
}

local function Migrate(saved)
  for version = (saved.version or 1) + 1, CURRENT do
    MIGRATIONS[version](saved)
    saved.version = version
  end
end
```

- Never rename a SavedVariables global or stored key without a migration that reads the old one; the old data is otherwise orphaned silently.
- Saved shapes, absent fields, and the difference between `nil` and `false` are a public interface: other characters, older versions, and companion tools read them.

## Keep them small and safe

- Save IDs and numbers, not links or display text, unless the link is the key.
- Don't save derived data: profits, sorted lists, indexes, names, icons.
- Prune by age, cap counts, and drop data for what no longer exists.
- Keep any one file well under 262,143 unique constants; past that it fails to load and the next save erases it. Store bulk data as printable text in pieces.
- Handle `SAVED_VARIABLES_TOO_LARGE`, which fires when loading runs out of memory and means those variables won't be saved.
- Split volatile bulk data into a separate SavedVariables name or a separate addon, so a failure there doesn't take settings with it.
