# Measuring

A performance change isn't done until it has numbers from before and after, measured the same way. Prefer the project's own benchmark (its conventions file names it); use the tools here to fill gaps or to check in game.

## In the game

### C_AddOnProfiler

Always on; no CVar needed. Times are in milliseconds and reset on reload.

```lua
local metric = Enum.AddOnProfilerMetric
print(C_AddOnProfiler.GetAddOnMetric("MyAddon", metric.RecentAverageTime))
print(C_AddOnProfiler.GetAddOnMetric("MyAddon", metric.PeakTime))
print(C_AddOnProfiler.GetAddOnMetric("MyAddon", metric.CountTimeOver5Ms))
```

- Metrics: `SessionAverageTime`, `RecentAverageTime` (last 60 ticks), `EncounterAverageTime`, `LastTime`, `PeakTime`, and `CountTimeOver1Ms` through `CountTimeOver1000Ms`.
- `GetOverallMetric(metric)` covers all addons; `GetApplicationMetric(metric)` the whole client.
- Attribution:
  - A frame's or timer's time goes to the addon that **created** it, and `OnEvent` time goes to the frame's owner. Opening another addon's frame from your code can charge its OnUpdate to you.
  - Mouse scripts (`OnClick`, `OnEnter`, `OnLeave`, `OnMouseDown`, `OnMouseUp`) aren't profiled, and neither is `/run` code.
  - A tooltip post-call is charged to whoever called the tooltip's setter.
- The AddOn list shows these figures to players. Every 10 seconds out of combat, Blizzard checks them and can show a chat warning or a popup offering to disable the addon (`Blizzard_AddOnPerformance`). Thresholds are server-controlled.

### One call: MeasureCall

```lua
local results, first = C_AddOnProfiler.MeasureCall(MyFunction, argument)
print(results.elapsedMilliseconds, results.allocatedBytes, results.deallocatedBytes)
```

`allocatedBytes` is the number to watch for garbage: run it before and after a change.

### Repeated calls: BenchmarkUtil

Blizzard ships a harness (`Blizzard_SharedXML/BenchmarkUtil.lua`) that runs `MeasureCall` per iteration and summarizes min, max, mean, standard deviation and a 95% confidence interval. The garbage-collector mixin collects and stops the collector around each iteration, so allocation doesn't trigger collection mid-measurement.

```lua
/run local b = CreateFromMixins(ScriptBenchmarkMixin, ScriptBenchmarkGarbageCollectorControlMixin) b.RunIteration = function() MyAddon.Refresh() end local s = BenchmarkUtil.SummarizeResults(BenchmarkUtil.RunBenchmark(b, 50)) print(s.elapsedMilliseconds.mean, s.allocatedBytes.mean)
```

### Clocks

- `debugprofilestop()`: milliseconds since an arbitrary start, high precision. Take differences.
- **Never call `debugprofilestart()`.** It resets the clock every addon reads.
- `GetTimePreciseSec()`: seconds, not cached per frame.
- `GetTime()`: cached once per frame, so useless for timing work inside a frame.

### Older APIs

- `GetAddOnCPUUsage`, `GetFunctionCPUUsage`, `GetEventCPUUsage` need the `scriptProfile` CVar set to 1 and a reload, slow every Lua call while on, and leave out time spent inside API calls. Use C_AddOnProfiler instead.
- `UpdateAddOnMemoryUsage()` walks the whole heap and hitches. Blizzard's AddOn list calls it at most every 15 seconds. Use it on demand from a debug command, never in combat, never on a timer. `GetAddOnMemoryUsage` returns the value from the last update, garbage included, so it saw-tooths.
- `collectgarbage("count")` is the whole UI's heap in KB.

### Checking the script time limit

The client stops a script that runs too long, with "script ran too long" at whatever line was running. Mainline meters Lua time per second with a burst allowance. Read the current numbers in game instead of assuming them:

```lua
/run for k, v in pairs(GetScriptBucketThrottleLimits()) do print(k, v) end
```

If the error kills a coroutine, `coroutine.resume` returns false and the coroutine is dead. A worker must report that with `geterrorhandler()` and leave the addon able to start the job again.

### Restrictions

To check behavior under combat, encounter and instance restrictions without being in one, set any of `addonCombatRestrictionsForced`, `addonEncounterRestrictionsForced`, `addonMapRestrictionsForced`, `addonChatRestrictionsForced` to 1. They reset on restart.

## Outside the game

A plain Lua 5.1 run of the addon's files under fake game APIs catches most regressions before they reach the client:

- **Transfers well:** algorithmic cost (O(n) vs O(n²)), allocation counts and sizes, how work splits across frames, VM limits.
- **Doesn't transfer:** absolute times (the client is several times slower), anything that happens in C: layout, rendering, API cost, the client's collector scheduling.

Method:

- Use realistic sizes: a full auction house scan is 100k–240k auctions; a long item list is tens of thousands of rows. Small inputs hide quadratic code.
- Warm up, then take the median of several runs. Single runs vary by about ±10%.
- Report the worst frame, not only total time; a job spread over 40 frames can still have one 30 ms frame.
- Stop the collector while timing operation cost, then run again with it on to see collection.
- Compare on the same machine, back to back.

## Specs that guard performance

Timings flake in CI; counts don't. Lock in cheap behavior with specs that assert:

- API calls per event or per scan, by wrapping the fake (for example "reads each item's quality once").
- Sorts per refresh, by wrapping `table.sort` in the test environment.
- Data-provider resets per refresh (`SetDataProvider` call count).
- Frames a budgeted job takes at a given budget, with a fake clock: more budget, fewer frames.
- In-flight limits (no more than N item loads at once) and per-frame caps.
- That an OnUpdate script is cleared once work ends.
- Constant headroom in generated data: compile it and keep each function below about 80% of 262,143 constants.

## Reporting

State the measurement in the change: what ran, on what data size, before and after, worst frame and memory where they moved. For a change players notice, put the before-and-after numbers in the changelog in players' words ("its longest frame dropped from about 50 ms to about 20").
