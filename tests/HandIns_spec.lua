local NewEnvironment = dofile("tests/support/Environment.lua")

describe("HandIns", function()
  -- Apprentice Fabrics: 10 Favor, filled by 2 Cured Light Hide or 20 Bolt of Linen Cloth.
  local FABRICS, CURED_LIGHT_HIDE, LINEN_BOLT, LIGHT_HIDE = 248702, 4231, 2996, 783

  local environment
  local ns, recipes, typical, typicalReasons, current

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    ns = {}
    recipes, typical, typicalReasons, current = {}, {}, {}, {}
    ns.RecipeBook = {
      GetRecipes = function(itemID)
        return recipes[itemID] or {}
      end,
    }
    ns.Database = {
      GetLatestBuyout = function(itemID)
        return current[tonumber(itemID)]
      end,
      GetVendorPrice = function()
        return nil
      end,
    }
    ns.RollingMarketValue = {
      Get = function(dbKeys)
        local itemID = tonumber(dbKeys[1])
        local reasons = typicalReasons[itemID] or {}
        return typical[itemID] and { value = typical[itemID], isUncertain = #reasons > 0, reasons = reasons }
      end,
    }
    assert(loadfile("src/CraftingPlanner.lua"), "loads CraftingPlanner.lua")("Arbitrage", ns)
    assert(loadfile("src/Crafting.lua"), "loads Crafting.lua")("Arbitrage", ns)
    assert(loadfile("src/WaylaidCrates.lua"), "loads WaylaidCrates.lua")("Arbitrage", ns)
    assert(loadfile("src/HandIns.lua"), "loads HandIns.lua")("Arbitrage", ns)
  end)

  it("fills with the cheapest bundle and spreads its cost, less the coin, over the crate's Favor", function()
    setfenv(1, environment)
    typical[CURED_LIGHT_HIDE] = 1000
    typical[LINEN_BOLT] = 150
    typical[FABRICS] = 500

    local prices = assert(ns.HandIns.Price(FABRICS))
    assert.are.equal(500, prices.coin)
    local price = prices.typical
    assert.are.equal("waylaid:" .. FABRICS .. ":" .. CURED_LIGHT_HIDE, price.fill.recipeKey)
    assert.are.equal(2, price.fill.leaves[CURED_LIGHT_HIDE].quantity)
    assert.are.equal(150, price.fillPerReward)
    assert.are.equal(200, price.buyAndFillPerReward)
    assert.is_false(price.isUncertain)

    typical[LINEN_BOLT] = 50
    price = assert(ns.HandIns.Price(FABRICS)).typical
    assert.are.equal("waylaid:" .. FABRICS .. ":" .. LINEN_BOLT, price.fill.recipeKey)
    assert.are.equal(50, price.fillPerReward)
  end)

  it("goes below zero when the hand-in's coin covers the bundle", function()
    setfenv(1, environment)
    typical[CURED_LIGHT_HIDE] = 100

    assert.are.equal(-30, assert(ns.HandIns.Price(FABRICS)).typical.fillPerReward)
  end)

  it("makes a bundle's material when a known recipe costs less than buying it", function()
    setfenv(1, environment)
    recipes[CURED_LIGHT_HIDE] = {
      { recipeKey = "cure", outputQuantity = 1, reagents = { { itemID = LIGHT_HIDE, quantity = 1 } } },
    }
    typical[CURED_LIGHT_HIDE] = 100
    typical[LIGHT_HIDE] = 30
    typical[LINEN_BOLT] = 15

    local fill = assert(ns.HandIns.Price(FABRICS)).typical.fill
    assert.are.equal(60, fill.cost)
    assert.are.equal(2, fill.leaves[LIGHT_HIDE].quantity)
    assert.is_nil(fill.leaves[CURED_LIGHT_HIDE])
  end)

  it("prices Current from the cheapest listings and leaves out buying a crate nobody lists", function()
    setfenv(1, environment)
    typical[CURED_LIGHT_HIDE] = 1000
    typical[FABRICS] = 500
    current[CURED_LIGHT_HIDE] = 800

    local price = assert(ns.HandIns.Price(FABRICS)).current
    assert.are.equal(110, price.fillPerReward)
    assert.is_nil(price.container)
    assert.is_nil(price.buyAndFillPerReward)
  end)

  it("has no fill when no bundle has a price", function()
    setfenv(1, environment)
    typical[FABRICS] = 50

    local price = assert(ns.HandIns.Price(FABRICS)).typical
    assert.is_nil(price.fill)
    assert.is_nil(price.fillPerReward)
    assert.are.equal(50, price.container)
  end)

  it("is uncertain when the bundle's or the crate's price rests on thin data", function()
    setfenv(1, environment)
    typical[CURED_LIGHT_HIDE] = 1000
    typical[FABRICS] = 500
    typicalReasons[CURED_LIGHT_HIDE] = { "prices swing a lot" }
    typicalReasons[FABRICS] = { "fewer than 3 days of scans", "prices swing a lot" }

    local price = assert(ns.HandIns.Price(FABRICS)).typical
    assert.is_true(price.isUncertain)
    assert.are.same({ "prices swing a lot", "fewer than 3 days of scans" }, price.reasons)
  end)

  it("names the cheapest bundle and fills the crate with it as a craft of the crate and the bundle", function()
    setfenv(1, environment)
    typical[CURED_LIGHT_HIDE] = 1000
    typical[LINEN_BOLT] = 50

    local price = assert(ns.HandIns.Price(FABRICS)).typical
    assert.are.same({ itemID = LINEN_BOLT, quantity = 20 }, price.material)

    local recipe = assert(ns.HandIns.GetFillRecipe(FABRICS, price.fill.recipeKey))
    assert.are.equal(FABRICS, recipe.outputItemID)
    assert.are.equal(1, recipe.outputQuantity)
    assert.are.same({ { itemID = FABRICS, quantity = 1 }, { itemID = LINEN_BOLT, quantity = 20 } }, recipe.reagents)

    assert.is_nil(ns.HandIns.GetFillRecipe(248711, price.fill.recipeKey), "rejects another crate's bundle")
    assert.is_nil(ns.HandIns.GetFillRecipe(LINEN_BOLT, price.fill.recipeKey), "rejects a material as the hand-in")
  end)

  it("prices only crates", function()
    setfenv(1, environment)
    assert.is_nil(ns.HandIns.Price(CURED_LIGHT_HIDE))
    assert.are.equal(30, #ns.HandIns.GetItemIDs("crate"))
  end)
end)
