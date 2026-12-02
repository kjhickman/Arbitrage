# Lua 5.1 costs

WoW runs a modified PUC Lua 5.1, not LuaJIT. Unless a row says otherwise, numbers come from **desktop PUC Lua 5.1.5** on a fast x86-64 machine (median of 7 runs after a warm-up, collector stopped). Use them for ratios, not absolute times: one in-game measurement on a mid-range PC ran the same table loops 4–12× slower. Primary sources: Roberto Ierusalimschy, *Lua Performance Tips* (lua.org/gems/sample.pdf), the lua-users wiki, and the Lua 5.1 source.

## Variable access

| Operation | ns |
|---|---|
| empty loop iteration | 3.0 |
| read a local / upvalue / global | 3.4 / 4.1 / 5.9 |
| `math.floor(i)` through the global table | 17.1 |
| `floor(i)` from an upvalue | 12.3 |

A global read costs about 2.5 ns more than a local, and `lib.func` about 5 ns more. Over a million calls that's a few milliseconds; over a hundred, nothing. In-game, caching ten unit API functions as locals saved 2.6%, while hoisting a `parent.colors.reaction` chain out of a loop saved 13–21% (wowinterface.com oUF thread, t=56713).

Rule: hoist chains and library functions out of loops that run 10k+ times or every frame. Don't localize file-wide for speed.

## Fields, methods and OOP layers

| Operation | ns |
|---|---|
| `obj.v` | 7.4 |
| `obj.a.b.c` | 13.3 |
| plain function call `f(o)` | 15.5 |
| `o:get()`, method on the metatable | 21.7 |
| `o:get()` through a 3-deep `__index` chain | 30.5 |
| `__index` as a function (proxy) | 40.2 |

Accessor layers and inheritance chains only matter at scan scale (hundreds of thousands of calls). Mixins copy methods onto the object, so a mixin method call costs a field read plus a call, like a plain table of functions.

## Closures

Every time a `function` expression runs, it makes a new closure: 40 bytes, 48 with one upvalue (64-bit). Creating one per iteration cost 39 ns against 27 ns for a hoisted one, plus the garbage. Hoist callbacks out of loops and handlers; pass data through arguments or a shared table.

## Varargs

| Case | ns per call |
|---|---|
| 5 named parameters | 21.9 |
| pass-through `f(...)` | 38.9 |
| `{...}` with 5 values | 100.8, plus 144 B |
| `select(i, ...)` loop over 5 values | 148.7 |
| `select(i, ...)` loop over 50 values | 1,878 (quadratic) |

`select("#", ...)` and pass-through are fine. `{...}` allocates; `select(i, ...)` in a loop is O(n²).

## Tables

| Case | ns | Allocated |
|---|---|---|
| `{}` then 3 array sets | 101.8 | 128 B |
| `{1, 2, 3}` | 28.6 | 112 B |
| `{}` then `.x .y .z` | 116.6 | 224 B |
| `{x = 1, y = 2, z = 3}` | 47.4 | 224 B |
| reuse one table | 15.3 | none |

- Tables grow by rehashing to the next power of two. A constructor sizes the table up front, so fill fields in the constructor when you can.
- `table.create(arraySize, hashSize)` preallocates on Mainline clients.
- Mainline adds C helpers: `table.count`, `table.isempty`, `table.keys`, `table.values`, `table.indexof`, `table.contains`, `table.removevalue`, `table.removeunordered` (O(1) swap-remove), plus `wipe`/`table.wipe`.
- Memory per object (64-bit): array slot 16 B, hash node 40 B, 3-field record 224 B, coroutine about 1.3 KB.

### Appending and length

| Building a 1M list | ns per append |
|---|---|
| running counter `n = n + 1; t[n] = v` | 7.8 |
| `t[#t + 1] = v` | 41.3 |
| `table.insert(t, v)` | 48.7 |
| `table.insert(t, 1, v)` (front) | 40,562 (811 ms for 20k) |

`#t` is a binary search when the array part isn't full: 3.7 ns on 3 items, 17.3 ns on 1M. The counter matters only in bulk builds. Never insert at the front or remove from the front in a loop.

### Iteration

| Over a 1M-element array | ns per element |
|---|---|
| numeric `for` | 5.9 |
| `pairs` | 13.9 |
| `ipairs` | 15.1 |
| a `forEach(t, fn)` helper | 19.2 |
| `pairs` over a 1M-key hash of strings | 139.8 |

On a 10k-row UI list the difference between loops is a tenth of a millisecond: write what reads best. Prefer arrays to hashes for bulk passes. Never clear a table with `while next(t) do ... end`: quadratic, 20 s for 100k items against 0.04 s with `wipe`.

## Strings

- Every string is interned: comparing and indexing by a string is a pointer comparison. Making a new string hashes it, copies it, and allocates about 24 bytes plus its length.
- One `a .. ":" .. b .. ":" .. c` expression is a single CONCAT operation (29 ns). `s = s .. x` in a loop copies the growing string each time: 9.9 ms for 5k pieces against 0.1 ms with a buffer and `table.concat`.
- Number to string: `string.format("%d", n)` 199 ns, `tostring(n)` 275 ns, `"" .. n` 289 ns. `string.format` was faster than `..` for mixed number and text output.
- `tonumber("12345")` is 49 ns; `value + 0` on a numeric string is cheaper still.

### Keys built from strings

| 100k lookups | ns per lookup |
|---|---|
| `cache[id .. ":" .. q]` | 242 |
| `cache[string.format("%d:%d", id, q)]` | 114.5 |
| `nested[id][q]` | 18.5 |
| packed number `cache[id * 8 + q]` | 18.4 |

Integer keys also take half the memory of `"i:" .. id` keys. Build string keys once, when the data arrives, never per lookup.

### Patterns

| Call on an item link | ns |
|---|---|
| `string.byte(s, 1) == 124` | 22.0 |
| `string.find(s, "item:", 1, true)` (plain) | 24.5 |
| anchored `match(s, "^item:(%d+)")` | 74.6 |
| unanchored `match(link, "item:(%d+)")` plus `tonumber` | 193 |
| failing unanchored match | 338 |
| `gsub` colour strip | 441 |
| `gmatch("[^:]+")` split | 693, plus 88 B |

Anchor patterns with `^`. Use plain `find` for literal text. Parse a link once and keep the parts; build a precomputed pattern instead of splitting into a table. Mainline also has `string.contains`, `startswith`, `endswith`, `trim`, and `strsplit` in C (speed unmeasured).

## Sorting

- `table.sort` is a quicksort: not stable, no shortcut for sorted input.
- A comparator must be a strict order. `>=` raises "invalid order function for sorting" or silently mis-sorts. Break ties on a unique field so the result is deterministic.
- A 10k sort called its comparator 141,911 times, about n·log₂n. Whatever the comparator does, it does about 14 times per element.

| 10k items | ms |
|---|---|
| numbers, default `<` | 1.57 |
| numbers, with a comparator | 4.30 |
| rows by `a.profit > b.profit` | 5.60 |
| comparator calls `GetProfit()` | 10.0 |
| precompute keys, then sort | 6.24 total |
| 100k rows by a field | 122.6 |

- Precompute each key once, then sort.
- Packing a key into one number (`sign * value * scale + rank`) lets `table.sort` run with no comparator at all, the fastest form.
- A sort can't yield partway (no yielding across a C call), so a sort of 100k+ rows is one frame. Sort in runs and merge across frames, or sort only what's shown (top-K by insertion: 9 ms for the top 50 of 50k).

## Memoization

A 50-step computation cost 413 ns; a memo hit 21 ns. Memoize per item what can't change during the session (quality, item class, disenchant outcomes) in a plain table. Memoize derived values that can change (prices, profits) with a version stamp or an explicit invalidate.

## Garbage and memory

- The collector is incremental and paced by allocation: it does work in proportion to bytes allocated, with default pause and step multiplier of 200 (stock 5.1; WoW's own settings are unverified). Total collector work tracks how fast you allocate.
- Every addon and Blizzard's UI share one Lua state. Your garbage makes the collector run more for everyone, and `collectgarbage("count")` is the whole UI's heap.
- A full `collectgarbage("collect")` cost about 0.4 ms per MB of live heap: 55 ms at 142 MB. Don't call it outside debug tools, and don't change `setpause` or `setstepmul`; they're global.
- **One huge table makes big collector steps.** The collector marks a whole table in one step. With steady garbage, the worst step was 3.3 ms with 2M numbers in one table against 1.0 ms for the same data in 2000 tables, and 8.1 ms for 500k string keys in one hash against 1.7 ms split into 500. Averages were nearly the same; only the spikes differ. Shard maps above about 100k entries.
- **`wipe` keeps capacity.** A scratch table that once held 100k keys keeps its 131k-slot hash part (about 5 MB), and every later `wipe` or `pairs` over it costs 63 µs even with one key in it. After a scan-sized use, drop the table and make a new one.
- For small tables, `wipe` and refill costs about the same as a new table; the difference is later collector work. Pool tables only on measured hot paths.
- In Lua 5.1, strings are values and are never removed from weak tables. Weak-keyed tables work for frames and tables as keys.

## What doesn't help

- Localizing every global, `t[#t+1]` over `table.insert`, `ipairs` over `pairs`, `x * 0.5` over `x / 2`: nanoseconds.
- `bit.*` for arithmetic: slower in PUC Lua.
- `string.format` replaced by `..` "for speed": often slower.
- Pooling every small table: same CPU, more code.
- Forcing or tuning garbage collection.
- Coroutines for work under a millisecond: about 165 ns and 1.3 KB to create, for nothing.
