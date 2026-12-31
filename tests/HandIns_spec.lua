local NewEnvironment = dofile("tests/support/Environment.lua")

describe("HandIns", function()
  -- Apprentice Fabrics: 10 Favor, filled by 2 Cured Light Hide or 20 Bolt of Linen Cloth.
  local FABRICS, CURED_LIGHT_HIDE, LINEN_BOLT, LIGHT_HIDE = 248702, 4231, 2996, 783
  local SHOT_WRIT, FROST_WRIT, SHOT, FROST_POTION, HEAVY_STONE = 264037, 264056, 8069, 6050, 2838
  local SHOT_QUEST, FROST_QUEST = 94237, 94256

  local environment
  local ns, recipes, typical, typicalReasons, current

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    ns = {}
    recipes, typical, typicalReasons, current = {}, {}, {}, {}
    local function GetRecipes(itemID)
      return recipes[itemID] or {}
    end
    ns.RecipeBook = { GetRecipes = GetRecipes, GetMaterialRecipes = GetRecipes }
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
    ns.CraftsmansWrits = {
      [FROST_WRIT] = { tier = "expert", itemID = FROST_POTION, quantity = 1, questID = FROST_QUEST },
      [SHOT_WRIT] = { tier = "journeyman", itemID = SHOT, quantity = 200, questID = SHOT_QUEST },
    }
    assert(loadfile("src/HandIns.lua"), "loads HandIns.lua")("Arbitrage", ns)
  end)

  it("fills with the cheapest bundle and spreads its cost, less the coin, over the crate's Favor", function()
    setfenv(1, environment)
    typical[CURED_LIGHT_HIDE] = 1000
    typical[LINEN_BOLT] = 150
    typical[FABRICS] = 500

    local prices = assert(ns.HandIns.Price(FABRICS))
    assert.are.equal(500, prices.coin)
    assert.is_nil(prices.questID)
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

  it("lists crates separately from other items", function()
    setfenv(1, environment)
    assert.is_nil(ns.HandIns.Price(CURED_LIGHT_HIDE))
    assert.are.equal(30, #ns.HandIns.GetItemIDs("crate"))
  end)

  it("subtracts the Coin Pouch's average from both writ costs and can go below zero", function()
    setfenv(1, environment)
    current[FROST_POTION] = 1250
    current[FROST_WRIT] = 2500

    local prices = assert(ns.HandIns.Price(FROST_WRIT))
    assert.are.equal(225, prices.reward)
    assert.are.equal(18745, prices.coin)
    assert.are.equal(FROST_QUEST, prices.questID)
    assert.are.equal(2500, prices.current.container)
    assert.are.equal((1250 - 18745) / 225, prices.current.fillPerReward)
    assert.are.equal((2500 + 1250 - 18745) / 225, prices.current.buyAndFillPerReward)
  end)

  it("makes or buys all 200 requested items based on which costs less, even for an unlisted writ", function()
    setfenv(1, environment)
    recipes[SHOT] = {
      { recipeKey = "solid-shot", outputQuantity = 200, reagents = { { itemID = HEAVY_STONE, quantity = 2 } } },
    }
    current[SHOT] = 6
    current[HEAVY_STONE] = 150

    local price = assert(ns.HandIns.Price(SHOT_WRIT)).current
    assert.are.same({ itemID = SHOT, quantity = 200 }, price.material)
    assert.are.equal(2, price.fill.leaves[HEAVY_STONE].quantity)
    assert.is_nil(price.fill.leaves[SHOT])
    assert.are.equal((300 - 6992) / 175, price.fillPerReward)
    assert.is_nil(price.container)
    assert.is_nil(price.buyAndFillPerReward)

    current[HEAVY_STONE] = 1000
    price = assert(ns.HandIns.Price(SHOT_WRIT)).current
    assert.are.equal(200, price.fill.leaves[SHOT].quantity)
    assert.is_nil(price.fill.leaves[HEAVY_STONE])
    assert.are.equal((1200 - 6992) / 175, price.fillPerReward)
  end)

  it("gives the shopping list a recipe for the writ itself and the full request", function()
    setfenv(1, environment)
    local key = "writ:" .. SHOT_WRIT
    assert.are.same({
      recipeKey = key,
      outputItemID = SHOT_WRIT,
      outputQuantity = 1,
      reagents = { { itemID = SHOT_WRIT, quantity = 1 }, { itemID = SHOT, quantity = 200 } },
    }, ns.HandIns.GetFillRecipe(SHOT_WRIT, key))
    assert.is_nil(ns.HandIns.GetFillRecipe(FROST_WRIT, key), "rejects another writ's fill")
    assert.is_nil(ns.HandIns.GetFillRecipe(FABRICS, key), "a writ fill doesn't fill a crate")
    assert.is_nil(
      ns.HandIns.GetFillRecipe(SHOT_WRIT, "waylaid:" .. FABRICS .. ":" .. LINEN_BOLT),
      "rejects a crate key"
    )
    assert.is_nil(ns.HandIns.GetFillRecipe(SHOT, key), "rejects a material as the hand-in")
  end)

  it("chooses to make the request as the shopping list fills a writ nobody lists", function()
    setfenv(1, environment)
    recipes[SHOT] = {
      { recipeKey = "solid-shot", outputQuantity = 200, reagents = { { itemID = HEAVY_STONE, quantity = 2 } } },
    }
    current[SHOT] = 6
    current[HEAVY_STONE] = 150

    local key = assert(ns.HandIns.Price(SHOT_WRIT)).current.fill.recipeKey
    assert.are.same({ [SHOT] = "solid-shot" }, ns.Crafting.GetChoices(ns.HandIns.GetFillRecipe(SHOT_WRIT, key), true))
  end)

  it("lists only writs in item ID order for the Writs tab", function()
    setfenv(1, environment)
    assert.are.same({ SHOT_WRIT, FROST_WRIT }, ns.HandIns.GetItemIDs("writ"))
  end)
end)

describe("Hand-in catalogs", function()
  it("defines 150 writs with valid requests and distinct quests, and 30 crates", function()
    local data = {}
    assert(loadfile("src/CraftsmansWrits.lua"), "loads CraftsmansWrits.lua")("Arbitrage", data)
    assert(loadfile("src/WaylaidCrates.lua"), "loads WaylaidCrates.lua")("Arbitrage", data)
    local function NoPrice() end
    data.Crafting = { GetRecipeCosts = NoPrice }
    data.RollingMarketValue = { Get = NoPrice }
    data.Database = { GetLatestBuyout = NoPrice }
    assert(loadfile("src/HandIns.lua"), "loads HandIns.lua")("Arbitrage", data)
    local questIDs = {}
    local writCount, crateCount = 0, 0
    for writID, writ in pairs(data.CraftsmansWrits) do
      writCount = writCount + 1
      assert(data.HandIns.Price(writID))
      assert.is_true(writ.quantity > 0 and writ.quantity % 1 == 0, "positive whole quantity for writ " .. writID)
      local questID = writ.questID
      assert.is_true(
        type(questID) == "number" and questID > 0 and questID % 1 == 0,
        "valid quest ID for writ " .. writID
      )
      assert.is_nil(questIDs[questID], "unique quest ID for writ " .. writID)
      questIDs[questID] = true
      assert.are_not.equal(writID, writ.itemID, "a writ doesn't ask for itself")
      assert.is_nil(data.WaylaidCrates[writID], "a writ isn't also a crate")
    end
    for _ in pairs(data.WaylaidCrates) do
      crateCount = crateCount + 1
    end
    assert.are.equal(150, writCount)
    assert.are.equal(30, crateCount)

    local prices = assert(data.HandIns.Price(264116))
    assert.are.equal(300, prices.reward, "the Potion of Demonslaying writ pays Artisan reputation")
    assert.are.equal(45057, prices.coin, "the Potion of Demonslaying writ pays an Artisan Coin Pouch")
  end)
end)
