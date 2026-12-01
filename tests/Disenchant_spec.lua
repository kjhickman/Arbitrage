local NewEnvironment = dofile("tests/support/Environment.lua")

describe("Disenchant", function()
  local STRANGE_DUST, GREATER_MAGIC_ESSENCE, SMALL_GLIMMERING_SHARD, NEXUS_CRYSTAL = 10940, 10939, 10978, 20725
  local environment
  local ns, results, apiCalls, hasEnchanter, typicalPrices, currentPrices, sellPrices

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    apiCalls = {}
    hasEnchanter = true
    -- Disenchant Buddy's results for a green of item level 16 to 20, and an epic of 60 to 92.
    results = {
      [500] = {
        { itemId = STRANGE_DUST, probability = 75, minQuantity = 2, maxQuantity = 3 },
        { itemId = GREATER_MAGIC_ESSENCE, probability = 20, minQuantity = 1, maxQuantity = 2 },
        { itemId = SMALL_GLIMMERING_SHARD, probability = 5, minQuantity = 1, maxQuantity = 1 },
      },
      [600] = {
        { itemId = NEXUS_CRYSTAL, probability = 33, minQuantity = 1, maxQuantity = 1 },
        { itemId = NEXUS_CRYSTAL, probability = 67, minQuantity = 2, maxQuantity = 2 },
      },
    }
    typicalPrices = {
      [STRANGE_DUST] = { value = 1000, isUncertain = false, reasons = {} },
      [GREATER_MAGIC_ESSENCE] = { value = 2000, isUncertain = false, reasons = {} },
      [SMALL_GLIMMERING_SHARD] = { value = 4000, isUncertain = false, reasons = {} },
      [NEXUS_CRYSTAL] = { value = 100000, isUncertain = false, reasons = {} },
    }
    currentPrices = { [STRANGE_DUST] = 800, [GREATER_MAGIC_ESSENCE] = 3000, [SMALL_GLIMMERING_SHARD] = 4000 }
    sellPrices = {}

    DisenchantBuddy = {
      API = {
        v1 = {
          GetDisenchantResults = function(callerName, item)
            apiCalls[#apiCalls + 1] = { callerName, item }
            return results[item]
          end,
        },
      },
    }
    C_Item.GetItemInfo = function(itemID)
      return ({ [STRANGE_DUST] = "Strange Dust", [NEXUS_CRYSTAL] = "Nexus Crystal" })[itemID]
    end

    ns = {
      RecipeBook = {
        HasEnchanter = function()
          return hasEnchanter
        end,
      },
      RollingMarketValue = {
        Get = function(keys)
          return typicalPrices[tonumber(keys[1])]
        end,
      },
      Database = {
        GetLatestBuyout = function(itemID)
          return currentPrices[itemID]
        end,
      },
      Vendor = {
        GetSellPrice = function(itemID)
          return sellPrices[itemID]
        end,
      },
    }
    assert(loadfile("src/ItemTable.lua"), "loads ItemTable.lua")("Arbitrage", ns)
    assert(loadfile("src/Disenchant.lua"), "loads Disenchant.lua")("Arbitrage", ns)
    assert(loadfile("src/Opportunities.lua"), "loads Opportunities.lua")("Arbitrage", ns)
  end)

  it("needs Disenchant Buddy's API and a character on the realm with Enchanting", function()
    setfenv(1, environment)
    assert.is_true(ns.Disenchant.IsAvailable())

    hasEnchanter = false
    assert.is_false(ns.Disenchant.IsAvailable())
    assert.is_nil(ns.Disenchant.GetValue(500))
    assert.are.same({}, apiCalls, "doesn't ask what an item disenchants into when nobody can")

    hasEnchanter = true
    -- Disenchant Buddy before 2.10.0 kept its functions to itself.
    DisenchantBuddy = nil
    assert.is_false(ns.Disenchant.IsAvailable())
    assert.is_nil(ns.Disenchant.GetValue(500))
  end)

  it("expects each material's chance times its average count, sold after the Auction House cut", function()
    setfenv(1, environment)
    local disenchant = ns.Disenchant.GetValue(500)
    -- 75% of 2.5 dust at 950, 20% of 1.5 essences at 1,900, and 5% of a shard at 3,800.
    assert.are.equal(1781.25 + 570 + 190, disenchant.value)
    assert.is_false(disenchant.isUncertain)
    assert.are.same({}, disenchant.reasons)
    assert.are.same({
      { itemID = STRANGE_DUST, chance = 75, minQuantity = 2, maxQuantity = 3, value = 1781.25 },
      { itemID = GREATER_MAGIC_ESSENCE, chance = 20, minQuantity = 1, maxQuantity = 2, value = 570 },
      { itemID = SMALL_GLIMMERING_SHARD, chance = 5, minQuantity = 1, maxQuantity = 1, value = 190 },
    }, disenchant.outcomes)
    assert.are.same({ { "Arbitrage", 500 } }, apiCalls, "names Arbitrage as the caller")

    -- At Current prices: 75% of 2.5 dust at 760, 20% of 1.5 at 2,850, and 5% of one at 3,800.
    assert.are.equal(1425 + 855 + 190, ns.Disenchant.GetValue(500, true).value)
  end)

  it("adds up both chances at a material that drops in different counts", function()
    setfenv(1, environment)
    -- 33% of one and 67% of two Nexus Crystals at 95,000 each.
    assert.are.equal(31350 + 127300, ns.Disenchant.GetValue(600).value)
  end)

  it("sells a material to a vendor when that pays more, ignoring its uncertain Typical price", function()
    setfenv(1, environment)
    typicalPrices[STRANGE_DUST] = { value = 1000, isUncertain = true, reasons = { "prices swing a lot" } }
    sellPrices[STRANGE_DUST] = 960
    local disenchant = ns.Disenchant.GetValue(500)
    assert.are.equal(1800, disenchant.outcomes[1].value)
    assert.is_false(disenchant.isUncertain)

    sellPrices[STRANGE_DUST] = 0
    disenchant = ns.Disenchant.GetValue(500)
    assert.are.equal(1781.25, disenchant.outcomes[1].value, "a vendor paying nothing doesn't buy it")
    assert.is_true(disenchant.isUncertain)
    assert.are.same({ "prices swing a lot" }, disenchant.reasons)
  end)

  it("counts a material without a price as nothing and says so", function()
    setfenv(1, environment)
    currentPrices[GREATER_MAGIC_ESSENCE] = nil
    local disenchant = ns.Disenchant.GetValue(500, true)
    assert.are.equal(1425 + 190, disenchant.value)
    assert.is_nil(disenchant.outcomes[2].value)
    assert.is_true(disenchant.isUncertain)
    assert.are.same({ "no price for a disenchant material" }, disenchant.reasons)

    currentPrices[SMALL_GLIMMERING_SHARD] = nil
    assert.are.same({ "no price for a disenchant material" }, ns.Disenchant.GetValue(500, true).reasons)

    currentPrices[STRANGE_DUST] = nil
    assert.is_nil(ns.Disenchant.GetValue(500, true), "has no value without a priced material")
  end)

  it("leaves an outcome under a 1% chance out of whether the value is uncertain", function()
    setfenv(1, environment)
    results[700] = {
      { itemId = STRANGE_DUST, probability = 99.5, minQuantity = 1, maxQuantity = 1 },
      { itemId = NEXUS_CRYSTAL, probability = 0.5, minQuantity = 1, maxQuantity = 1 },
    }
    typicalPrices[NEXUS_CRYSTAL] = { value = 100000, isUncertain = true, reasons = { "fewer than 3 scans" } }
    local disenchant = ns.Disenchant.GetValue(700)
    assert.are.equal(945.25 + 475, disenchant.value)
    assert.is_false(disenchant.isUncertain)

    typicalPrices[NEXUS_CRYSTAL] = nil
    disenchant = ns.Disenchant.GetValue(700)
    assert.are.equal(945.25, disenchant.value)
    assert.is_false(disenchant.isUncertain)
  end)

  it("keeps what an item disenchants into once Disenchant Buddy knows, and survives its errors", function()
    setfenv(1, environment)
    ns.Disenchant.GetValue(500)
    ns.Disenchant.GetValue(500, true)
    assert.are.equal(1, #apiCalls)

    -- An item still loading has no results yet, so it's asked about again.
    assert.is_nil(ns.Disenchant.GetValue(800))
    results[800] = results[500]
    assert.is_not_nil(ns.Disenchant.GetValue(800))
    assert.are.equal(3, #apiCalls)

    -- A loaded item without results never disenchants.
    C_Item.IsItemDataCachedByID = function(itemID)
      return itemID == 850
    end
    assert.is_nil(ns.Disenchant.GetValue(850))
    assert.is_nil(ns.Disenchant.GetValue(850))
    assert.are.equal(4, #apiCalls)

    DisenchantBuddy.API.v1.GetDisenchantResults = function()
      error("Disenchant Buddy broke")
    end
    assert.is_nil(ns.Disenchant.GetValue(900))
  end)

  it("describes an outcome by its chance, count, and material", function()
    setfenv(1, environment)
    local outcomes = ns.Disenchant.GetValue(500).outcomes
    assert.are.equal("75% 2-3x Strange Dust", ns.Disenchant.DescribeOutcome(outcomes[1]))
    assert.are.equal("5% 1x Item #10978", ns.Disenchant.DescribeOutcome(outcomes[3]), "names a material by ID")
    assert.are.equal(
      "99.5% 1x Nexus Crystal",
      ns.Disenchant.DescribeOutcome({ itemID = NEXUS_CRYSTAL, chance = 99.5, minQuantity = 1, maxQuantity = 1 })
    )
  end)
end)
