local NewEnvironment = dofile("tests/support/Environment.lua")

describe("RollingMarketValue", function()
  local environment
  local DAY = 24 * 60 * 60
  local ns, now

  -- Saves a full scan of the market values given by key.
  local function SaveScan(values, at)
    local columns = { keys = {}, marketValues = {} }
    for key, value in pairs(values) do
      columns.keys[#columns.keys + 1] = key
      columns.marketValues[#columns.marketValues + 1] = value
    end
    ns.Database.SaveScan(columns, at)
  end

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    now = 20 * DAY + DAY / 2
    ARBITRAGE_DATABASE = nil
    ARBITRAGE_IMPORT = nil

    function GetRealmName()
      return "Test Realm"
    end

    function RegionalUniqueNamesEnabled()
      return false
    end

    function UnitFactionGroup()
      return "Alliance"
    end

    function GetCurrentRegion()
      return 1
    end

    function time()
      return now
    end

    ns = {}
    assert(loadfile("src/Realm.lua"), "loads Realm.lua")("Arbitrage", ns)
    assert(loadfile("src/Terminology.lua"), "loads Terminology.lua")("Arbitrage", ns)
    assert(loadfile("src/Profile.lua"), "loads Profile.lua")("Arbitrage", ns)
    assert(loadfile("src/Database.lua"), "loads Database.lua")("Arbitrage", ns)
    assert(loadfile("src/RollingMarketValue.lua"), "loads RollingMarketValue.lua")("Arbitrage", ns)
    ns.Database.Init()

    SaveScan({ item = 100 }, now - 100)
    SaveScan({ item = 300 }, now - 200)
    SaveScan({ item = 100 }, now - 2 * DAY)
  end)

  it("averages daily scans before weighting days and reports limited coverage", function()
    setfenv(1, environment)
    local result = assert(ns.RollingMarketValue.Get({ "item" }))
    assert(result.value == 167, "averages scans within a day before weighting days")
    assert(result.dayCount == 2 and result.scanCount == 3, "reports contributing days and scans")
    assert.are.same({ "fewer than 3 days of scans" }, result.reasons)
    assert.is_true(result.isUncertain)
  end)

  it("rounds a half-copper estimate consistently as time passes without new scans", function()
    setfenv(1, environment)
    local latest = 20000 * DAY
    now = latest
    SaveScan({ tie = 10001 }, latest - 2 * DAY)
    SaveScan({ tie = 10002 }, latest - 2 * DAY + 1)
    SaveScan({ tie = 10000 }, latest)

    -- The older day's 10001.5 gets half the weight, giving an average of exactly 10000.5.
    for _, elapsed in ipairs({ 0, 4, DAY }) do
      now = latest + elapsed
      assert.are.equal(10001, assert(ns.RollingMarketValue.Get({ "tie" })).value)
    end
  end)

  it("explains too few scans and prices that swing from day to day", function()
    setfenv(1, environment)
    SaveScan({ swing = 100 }, now - 300)
    SaveScan({ swing = 300 }, now - DAY - 300)
    local result = assert(ns.RollingMarketValue.Get({ "swing" }))
    assert.are.same({ "fewer than 3 days of scans", "fewer than 3 scans", "prices swing a lot" }, result.reasons)
  end)

  it("prices each item from its own days, whatever was priced before it", function()
    setfenv(1, environment)
    SaveScan({ swing = 100 }, now - 300)
    SaveScan({ swing = 300 }, now - DAY - 300)
    SaveScan({ steady = 200 }, now - 300)
    assert(ns.RollingMarketValue.Get({ "swing" }))
    local result = assert(ns.RollingMarketValue.Get({ "steady" }))
    assert.are.equal(1, result.dayCount)
    assert.are.equal(0, result.volatility)
  end)

  it("counts whole days back to the one fourteen days ago", function()
    setfenv(1, environment)
    -- Fourteen days before day 20's noon falls on day 6, so all of day 6 counts and day 5 does not.
    SaveScan({ edge = 50 }, 6 * DAY + 60)
    SaveScan({ outside = 50 }, 6 * DAY - 60)
    assert.are.equal(50, assert(ns.RollingMarketValue.Get({ "edge" })).value)
    assert.is_nil(ns.RollingMarketValue.Get({ "outside" }))
  end)

  it("gives rows a history's value and whether it's uncertain, for the reasons a tooltip lists", function()
    setfenv(1, environment)
    for day = 0, 2 do
      SaveScan({ steady = 200, swing = day == 1 and 600 or 200 }, now - day * DAY)
      SaveScan({ stale = 200 }, now - (day + 4) * DAY)
    end
    SaveScan({ old = 50 }, 6 * DAY - 60)

    local function ValueOf(key)
      return { ns.RollingMarketValue.ValueOf(assert(ns.Database.Get(key)), now) }
    end
    assert.are.same({ 200, false }, ValueOf("steady"))
    assert.are.same({ 200, true }, ValueOf("stale"))
    assert.are.same({ 167, true }, ValueOf("item"), "has two days of scans")
    -- Day weights of 1, 0.707, and 0.5 average 200, 600, and 200 to 328.
    assert.are.same({ 328, true }, ValueOf("swing"))
    assert.is_nil(ValueOf("old")[1])
    for _, key in ipairs({ "steady", "stale", "item", "swing" }) do
      local market = assert(ns.RollingMarketValue.Get({ key }))
      assert.are.same({ market.value, #market.reasons > 0 }, ValueOf(key), key)
    end
  end)

  it("reports when a generic fallback key supplies the market value", function()
    setfenv(1, environment)
    local result = assert(ns.RollingMarketValue.Get({ "missing", "item" }))
    assert.are.equal(167, result.value)
    assert.are.same({ "fewer than 3 days of scans", "priced from the base item" }, result.reasons)
  end)

  it("reports the time, age and staleness of the latest observation", function()
    setfenv(1, environment)
    local latest = now - 100
    now = 25 * DAY + DAY / 2
    local result = assert(ns.RollingMarketValue.Get({ "item" }))
    assert.are.equal(latest, result.latest)
    assert(result.latestAgeDays == 5, "reports the age of the latest observation")
    assert.are.same({ "fewer than 3 days of scans", "last seen over 3 days ago" }, result.reasons)
  end)
end)
