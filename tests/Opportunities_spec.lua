local NewEnvironment = dofile("tests/support/Environment.lua")

describe("Opportunities", function()
  local environment
  local ns, sellPrices, requestedItemIDs, settings, currentCharacter
  local outputs, marketValues, typicalCosts, minimumCosts, latestBuyouts, sales

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    sellPrices = {}
    requestedItemIDs = {}
    C_Item = {
      RequestLoadItemDataByID = function(itemID)
        requestedItemIDs[#requestedItemIDs + 1] = itemID
      end,
    }
    settings = {
      showUncertainOpportunities = true,
      minimumCurrentProfit = 0,
      minimumTypicalProfit = 0,
      minimumRoi = 0,
      minimumSaleRate = 0,
      craftingWindowMinimumProfit = 1,
      opportunityProfession = "",
      opportunityCrafter = "",
      minimumSkillUp = "",
      opportunitySaleMethod = "",
    }
    currentCharacter = "Main"
    outputs = {
      {
        outputItemID = 100,
        sources = {
          { characterName = "Alt", professionName = "Alchemy", recipeKey = "shared" },
          { characterName = "Main", professionName = "Alchemy", recipeKey = "alternative" },
          { characterName = "Main", professionName = "Alchemy", recipeKey = "shared" },
        },
      },
      {
        outputItemID = 200,
        sources = {
          { characterName = "Main", professionName = "Blacksmithing", recipeKey = "item-200" },
        },
      },
      {
        outputItemID = 250,
        sources = {
          { characterName = "Main", professionName = "Tailoring", recipeKey = "item-250" },
        },
      },
      {
        outputItemID = 260,
        sources = {
          { characterName = "Main", professionName = "Tailoring", recipeKey = "item-260" },
        },
      },
      { outputItemID = 300, sources = {} },
      { outputItemID = 400, sources = {} },
    }
    marketValues = {
      [100] = { value = 10000, isUncertain = false, reasons = {} },
      [200] = { value = 10000, isUncertain = true, reasons = { "limited scans" } },
      [250] = { value = 10000, isUncertain = false, reasons = {} },
      [260] = { value = 10000, isUncertain = false, reasons = {} },
      [400] = { value = 10000, isUncertain = false, reasons = {} },
    }
    typicalCosts = {
      [100] = {
        cost = 4000,
        outputQuantity = 2,
        recipeKey = "shared",
        isUncertain = false,
        reasons = {},
      },
      [200] = {
        cost = 11000,
        outputQuantity = 1,
        recipeKey = "item-200",
        isUncertain = true,
        reasons = { "stale", "limited scans" },
      },
      [250] = {
        cost = 10000,
        outputQuantity = 1,
        recipeKey = "item-250",
        isUncertain = false,
        reasons = {},
      },
      [260] = {
        cost = 9500,
        outputQuantity = 1,
        recipeKey = "item-260",
        isUncertain = false,
        reasons = {},
      },
      [400] = { isUnknown = true },
    }
    minimumCosts = {
      [100] = {
        cost = 3000,
        outputQuantity = 2,
        recipeKey = "shared",
        isUncertain = false,
        reasons = {},
      },
      [200] = {
        cost = 9000,
        outputQuantity = 1,
        recipeKey = "item-200",
        isUncertain = false,
        reasons = {},
      },
    }
    latestBuyouts = { [100] = 2000, [200] = 12000 }
    sales = {}
    ns = {
      Vendor = {
        GetSellPrice = function(itemID)
          return sellPrices[itemID]
        end,
      },
      Config = {
        CURRENT_CHARACTER = "@current",
        Get = function(key)
          return settings[key]
        end,
      },
      Realm = {
        GetCharacterName = function()
          return currentCharacter
        end,
      },
      Crafting = {
        GetCostForItemID = function(itemID)
          return typicalCosts[itemID]
        end,
        GetScanCostForItemID = function(itemID, recipeKeys)
          local plan = minimumCosts[itemID]
          if plan and (not recipeKeys or recipeKeys[plan.recipeKey]) then
            return plan
          end
        end,
        GetRecipeCosts = function(recipes)
          local itemID = recipes[1].outputItemID
          return typicalCosts[itemID], minimumCosts[itemID]
        end,
      },
      Database = {
        IsIgnoredItem = function()
          return false
        end,
        GetLatestBuyout = function(itemID)
          return latestBuyouts[itemID]
        end,
        GetSales = function(itemID)
          return unpack(sales[itemID] or {})
        end,
      },
      RecipeBook = {
        SKILL_UP_RANKS = { easy = 1, medium = 2, optimal = 3 },
        GetCraftableOutputs = function()
          return outputs
        end,
      },
      RollingMarketValue = {
        Get = function(keys)
          return marketValues[tonumber(keys[1])]
        end,
      },
    }
    assert(loadfile("src/Disenchant.lua"), "loads Disenchant.lua")("Arbitrage", ns)
    assert(loadfile("src/Opportunities.lua"), "loads Opportunities.lua")("Arbitrage", ns)
  end)

  it("counts known, priced, and profitable outputs before visibility filters", function()
    setfenv(1, environment)
    settings.minimumTypicalProfit = 1
    local result = ns.Opportunities.Get()
    assert(result.totalCount == 6 and result.pricedCount == 4, "counts known and fully priced craftable outputs")
    assert.are.equal(2, result.profitableCount, "counts crafts with either profit above zero")
    assert.are.same(1, #result.items)
  end)

  it("carries each craft's region-wide sale rate when TradeSkillMaster has one", function()
    setfenv(1, environment)
    sales[100] = { 2400, 0.887 }
    local saleRates = {}
    for _, opportunity in ipairs(ns.Opportunities.Get().items) do
      saleRates[opportunity.itemID] = opportunity.saleRate or false
    end
    assert.are.same({ [100] = 0.887, [200] = false, [250] = false, [260] = false }, saleRates)
  end)

  it("carries each craft's Market Value and Buyout, and each profit as a share of its Craft Cost", function()
    setfenv(1, environment)
    local byItemID = {}
    for _, opportunity in ipairs(ns.Opportunities.Get().items) do
      byItemID[opportunity.itemID] = opportunity
    end
    local first, second = byItemID[100], byItemID[200]
    assert.are.same({ 10000, false, 2000, 5500 / 4000, -1100 / 3000 }, {
      first.marketValue,
      first.marketValueIsUncertain,
      first.buyout,
      first.roi,
      first.buyoutRoi,
    })
    assert.are.same({ 10000, true, 12000, -1500 / 11000, 2400 / 9000 }, {
      second.marketValue,
      second.marketValueIsUncertain,
      second.buyout,
      second.roi,
      second.buyoutRoi,
    })

    -- Listed for its Buyout Profit alone, without a Craft Cost to divide by.
    typicalCosts[100] = nil
    local unpriced = ns.Opportunities.Get().items[1]
    assert.are.equal(100, unpriced.itemID)
    assert.is_nil(unpriced.profit)
    assert.is_nil(unpriced.roi)
    assert.are.equal(-1100 / 3000, unpriced.buyoutRoi)
    assert.are.equal(10000, unpriced.marketValue)
  end)

  local function ItemIDs(result)
    local itemIDs = {}
    for index, opportunity in ipairs(result.items) do
      itemIDs[index] = opportunity.itemID
    end
    return itemIDs
  end

  describe("minimum ROI", function()
    it("grays out only the price side that falls short", function()
      setfenv(1, environment)
      settings.minimumRoi = 20
      local result = ns.Opportunities.Get()
      assert.are.same({ 100, 200 }, ItemIDs(result))
      assert.is_false(result.items[1].profitMissesFilters)
      assert.is_true(result.items[1].buyoutProfitMissesFilters)
      assert.is_true(result.items[2].profitMissesFilters)
      assert.is_false(result.items[2].buyoutProfitMissesFilters)
    end)

    it("includes an exact match without rounding up a smaller return", function()
      setfenv(1, environment)
      outputs = { outputs[1] }
      marketValues[100], latestBuyouts[100] = nil, nil
      minimumCosts[100] = nil
      typicalCosts[100].cost = 5000
      settings.minimumRoi = 20
      sellPrices[100] = 6000
      assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))

      sellPrices[100] = 5999
      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))

      settings.minimumRoi = 21
      typicalCosts[100].cost, sellPrices[100] = 81, 98
      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))
    end)

    it("includes a craft that costs nothing only if it earns a profit", function()
      setfenv(1, environment)
      outputs = { outputs[1] }
      minimumCosts[100] = nil
      typicalCosts[100].cost = 0
      settings.minimumRoi = 500
      marketValues[100].value = 2
      local result = ns.Opportunities.Get()
      assert.are.same({ 100 }, ItemIDs(result))
      assert.are.equal(1, result.items[1].profit)

      marketValues[100].value = 1
      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))
    end)

    it("requires both ROI and the profit minimum on each side with a profit minimum", function()
      setfenv(1, environment)
      outputs = { outputs[1] }
      latestBuyouts[100] = 3800
      settings.minimumRoi = 50
      settings.minimumTypicalProfit = 5000
      settings.minimumCurrentProfit = 500
      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))

      latestBuyouts[100] = 5000
      assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))

      typicalCosts[100].cost = 6000
      settings.minimumTypicalProfit = 5000
      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))
    end)
  end)

  describe("minimum sale rate", function()
    it("includes auction sales at the minimum and excludes lower or missing sale rates", function()
      setfenv(1, environment)
      settings.minimumSaleRate = 5
      sales[100] = { 1000, 0.05 }
      sales[200] = { 1000, 0.04999 }
      local result = ns.Opportunities.Get()
      assert.are.same({ 100 }, ItemIDs(result))
      assert.are.equal(4, result.pricedCount)
      assert.are.equal(2, result.profitableCount)
      assert.is_false(result.items[1].profitMissesFilters)
      assert.is_false(result.items[1].buyoutProfitMissesFilters)
    end)

    it("keeps a vendor sale without a sale rate and grays out an auction sale on the other side", function()
      setfenv(1, environment)
      settings.minimumSaleRate = 5
      sellPrices[100] = 3500
      sellPrices[200] = 20000
      local result = ns.Opportunities.Get()
      assert.are.same({ 100, 200 }, ItemIDs(result))
      assert.are.equal("auction", result.items[1].saleMethod)
      assert.are.equal("vendor", result.items[1].buyoutSaleMethod)
      assert.is_true(result.items[1].profitMissesFilters)
      assert.is_false(result.items[1].buyoutProfitMissesFilters)
      assert.is_false(result.items[2].profitMissesFilters)
      assert.is_false(result.items[2].buyoutProfitMissesFilters)
    end)

    it("does not price a narrower selection when no sale on the item can pass", function()
      setfenv(1, environment)
      outputs = { outputs[1] }
      settings.opportunityProfession = "Alchemy"
      settings.minimumSaleRate = 5
      sales[100] = { 1000, 0.01 }
      local calls = 0
      local GetCost = ns.Crafting.GetCostForItemID
      ns.Crafting.GetCostForItemID = function(itemID)
        calls = calls + 1
        return GetCost(itemID)
      end

      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))
      assert.are.equal(1, calls)

      calls = 0
      sales[100][2] = 0.05
      assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))
      assert.are.equal(2, calls)
    end)
  end)

  describe("skill-ups", function()
    it("includes skill-ups at or above the chosen difficulty and ignores unknown difficulties", function()
      setfenv(1, environment)
      for index, difficulty in ipairs({ "easy", "medium", "optimal", "unknown" }) do
        outputs[index].sources[1].skillUp = { points = 1, difficulty = difficulty }
      end

      settings.minimumSkillUp = "easy"
      assert.are.same({ 100, 200, 250 }, ItemIDs(ns.Opportunities.Get()))
      settings.minimumSkillUp = "medium"
      assert.are.same({ 200, 250 }, ItemIDs(ns.Opportunities.Get()))
      settings.minimumSkillUp = "optimal"
      assert.are.same({ 250 }, ItemIDs(ns.Opportunities.Get()))
    end)

    it("does not price a second time when no crafter can gain skill", function()
      setfenv(1, environment)
      outputs = { outputs[1] }
      settings.minimumSkillUp = "easy"
      local calls = 0
      local GetCost = ns.Crafting.GetCostForItemID
      ns.Crafting.GetCostForItemID = function(itemID)
        calls = calls + 1
        return GetCost(itemID)
      end

      local result = ns.Opportunities.Get()
      assert.are.same({}, ItemIDs(result))
      assert.are.equal(1, result.pricedCount)
      assert.are.equal(1, calls)

      calls = 0
      outputs[1].sources[1].skillUp = { points = 1, difficulty = "easy" }
      assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))
      assert.are.equal(2, calls)
    end)
  end)

  it("shows only crafts one crafter makes with the chosen profession, keeping the counts", function()
    setfenv(1, environment)
    settings.opportunityProfession = "Blacksmithing"
    local result = ns.Opportunities.Get()
    assert.are.same({ 200 }, ItemIDs(result))
    assert.are.equal(2, result.profitableCount)

    settings.opportunityProfession = ""
    settings.opportunityCrafter = "Alt"
    assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))

    settings.opportunityProfession = "Blacksmithing"
    assert.are.same({}, ItemIDs(ns.Opportunities.Get()))

    settings.opportunityCrafter = "Main"
    assert.are.same({ 200 }, ItemIDs(ns.Opportunities.Get()))
  end)

  it("follows the logged-in character for the current-character crafter filter", function()
    setfenv(1, environment)
    settings.opportunityCrafter = "@current"
    currentCharacter = "Alt"
    assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))

    currentCharacter = "Main"
    assert.are.same({ 100, 200, 250, 260 }, ItemIDs(ns.Opportunities.Get()))
  end)

  it("uses skill-up data only for the priced recipe and selected crafter", function()
    setfenv(1, environment)
    local sources = outputs[1].sources
    local skillUp = { points = 2, difficulty = "optimal" }
    sources[1].skillUp = skillUp
    sources[2].skillUp = skillUp

    local opportunity = ns.Opportunities.Get().items[1]
    assert.are.same({ sources[1], sources[3] }, opportunity.sources)
    assert.are.equal(skillUp, opportunity.sources[1].skillUp)

    settings.opportunityCrafter = "Main"
    opportunity = ns.Opportunities.Get().items[1]
    assert.are.same({ sources[3] }, opportunity.sources)
    assert.is_nil(opportunity.sources[1].skillUp)
  end)

  it("shows only crafts whose better sale is the chosen sale method, keeping the counts", function()
    setfenv(1, environment)
    sellPrices[200] = 20000
    settings.opportunitySaleMethod = "vendor"
    local result = ns.Opportunities.Get()
    assert.are.same({ 200 }, ItemIDs(result))
    assert.are.equal(2, result.profitableCount)

    settings.opportunitySaleMethod = "auction"
    assert.are.same({ 100, 250, 260 }, ItemIDs(ns.Opportunities.Get()))
  end)

  it("reports reliable per-item auction profits, per-craft totals, and sources for the selected recipe", function()
    setfenv(1, environment)
    local result = ns.Opportunities.Get()
    local opportunitiesByItemID = {}
    for _, opportunity in ipairs(result.items) do
      opportunitiesByItemID[opportunity.itemID] = opportunity
    end

    local first = opportunitiesByItemID[100]
    assert(first.outputQuantity == 2, "reports the selected recipe output quantity")
    assert(first.saleMethod == "auction", "identifies Auction House proceeds")
    assert(first.craftCost == 4000 and first.profit == 5500, "takes the AH cut and Craft Cost from Market Value")
    assert.are.same({
      saleProceeds = 19000,
      craftCost = 8000,
      profit = 11000,
    }, first.perCraft)
    assert(#first.sources == 2, "keeps only crafters who know the selected recipe")
    assert(first.sources[1].characterName == "Alt" and first.sources[2].characterName == "Main", "keeps source order")
    assert(not first.isUncertain and #first.reasons == 0, "keeps reliable opportunities unmarked")
    assert(not first.craftCostIsUncertain, "marks a reliable Craft Cost")
  end)

  it("deduplicates uncertainty reasons when both material and output Market Values are uncertain", function()
    setfenv(1, environment)
    local result = ns.Opportunities.Get()
    local opportunitiesByItemID = {}
    for _, opportunity in ipairs(result.items) do
      opportunitiesByItemID[opportunity.itemID] = opportunity
    end

    local second = opportunitiesByItemID[200]
    assert.are.equal(-1500, second.profit)
    assert(second.isUncertain, "combines output and crafting uncertainty")
    assert(
      table.concat(second.reasons, ",") == "limited scans,stale",
      "deduplicates uncertainty reasons in a stable order"
    )
    assert(second.craftCostIsUncertain, "marks an uncertain Craft Cost")
  end)

  it("lists every priced craft while both profit minimums are off", function()
    setfenv(1, environment)
    local result = ns.Opportunities.Get()
    assert(
      result.pricedCount == 4 and result.profitableCount == 2 and #result.items == 4,
      "lists unprofitable crafts without changing the profitable count"
    )
  end)

  it("hides crafts that do not clear the Typical minimum, independent of the crafting-window threshold", function()
    setfenv(1, environment)
    settings.minimumTypicalProfit = 5000
    settings.craftingWindowMinimumProfit = 1000000
    local result = ns.Opportunities.Get()
    assert.are.same({ 100 }, ItemIDs(result), "keeps only crafts clearing the threshold, whatever their Buyout Profit")

    settings.craftingWindowMinimumProfit = 0
    assert.same(result.items, ns.Opportunities.Get().items)

    settings.minimumTypicalProfit = 20000
    result = ns.Opportunities.Get()
    assert(#result.items == 0 and result.profitableCount == 2, "can hide every craft without hiding the count")
  end)

  it("lists only crafts that clear both minimums", function()
    setfenv(1, environment)
    settings.minimumTypicalProfit = 5000
    settings.minimumCurrentProfit = 1000
    assert.are.same({}, ItemIDs(ns.Opportunities.Get()), "needs more than either profit clearing its own")

    latestBuyouts[100] = 5000
    assert.are.same({ 100 }, ItemIDs(ns.Opportunities.Get()))
  end)

  it("prices each craft at Market Value and at Buyout prices with the same recipe", function()
    setfenv(1, environment)
    minimumCosts[100].leaves = { [101] = { itemID = 101, quantity = 2, price = 1500, source = "auction" } }
    local first = ns.Opportunities.Get().items[1]
    assert.are.equal(100, first.itemID)
    assert.are.equal(3000, first.buyoutCraftCost)
    assert.are.equal("auction", first.buyoutSaleMethod)
    assert.are.equal(-1100, first.buyoutProfit)
    assert.are.same(minimumCosts[100].leaves, first.buyoutMaterials)
  end)

  it("lists a craft when either profit passes the filters and marks the other", function()
    setfenv(1, environment)
    -- Craft 100 sells to the vendor at Buyout prices and craft 200 at Market Value.
    sellPrices[100] = 3500
    sellPrices[200] = 11000
    settings.opportunitySaleMethod = "auction"
    local result = ns.Opportunities.Get()
    assert.are.same({ 100, 200, 250, 260 }, ItemIDs(result))
    local first, second = result.items[1], result.items[2]
    assert.is_false(first.profitMissesFilters)
    assert.is_true(first.buyoutProfitMissesFilters)
    assert.is_true(second.profitMissesFilters)
    assert.is_false(second.buyoutProfitMissesFilters)

    -- Its Buyout Profit clears the minimum, but the sale method filter leaves it out.
    settings.minimumCurrentProfit = 1
    result = ns.Opportunities.Get()
    assert.are.same({ 200 }, ItemIDs(result), "meets a minimum only with a profit the other filters keep")
    assert.is_true(result.items[1].profitMissesFilters)

    sellPrices[100], sellPrices[200] = nil, nil
    settings.opportunitySaleMethod = ""
    settings.minimumCurrentProfit = 0
    result = ns.Opportunities.Get()
    assert.is_false(result.items[1].buyoutProfitMissesFilters, "shows all crafts without marking either profit")
    assert.is_false(result.items[2].profitMissesFilters)
    assert.is_falsy(result.items[3].buyoutProfitMissesFilters, "has nothing to mark without a Buyout Profit")
  end)

  it("never substitutes rolling AH prices for missing Buyouts and allows fixed vendor sales", function()
    setfenv(1, environment)
    latestBuyouts[100] = nil
    local first = ns.Opportunities.Get().items[1]
    assert.is_nil(first.buyoutProfit)
    assert.are.equal(3000, first.buyoutCraftCost, "keeps the cost when the item has no Buyout")

    sellPrices[100] = 3500
    first = ns.Opportunities.Get().items[1]
    assert.are.equal("auction", first.saleMethod)
    assert.are.equal("vendor", first.buyoutSaleMethod)
    assert.are.equal(500, first.buyoutProfit)
  end)

  it("hides crafts listed only for an uncertain Profit without changing the profitable count", function()
    setfenv(1, environment)
    settings.showUncertainOpportunities = false
    local result = ns.Opportunities.Get()
    assert.are.same({ 100, 200, 250, 260 }, ItemIDs(result), "keeps an uncertain Profit with a Buyout Profit")
    assert.is_true(result.items[2].profitMissesFilters)

    latestBuyouts[200] = nil
    result = ns.Opportunities.Get()
    assert(
      result.pricedCount == 4 and result.profitableCount == 1,
      "can hide uncertain opportunities without changing the profitable count"
    )
    assert.are.same({ 100, 250, 260 }, ItemIDs(result), "keeps reliable opportunities")
  end)

  it("rounds craft costs when switching to higher vendor proceeds", function()
    setfenv(1, environment)
    outputs = { { outputItemID = 500, sources = {} } }
    marketValues[500] = { value = 100, isUncertain = false, reasons = {} }
    typicalCosts[500] = {
      cost = 0.04,
      outputQuantity = 1,
      recipeKey = "batch-reagent",
      isUncertain = false,
      reasons = {},
    }
    local result = ns.Opportunities.Get()
    assert.are.equal(95, result.items[1].profit, "rounds a fraction of a copper away")

    sellPrices[500] = 120
    result = ns.Opportunities.Get()
    local vendor = result.items[1]
    assert(vendor.saleMethod == "vendor", "selects higher vendor proceeds")
    assert(vendor.profit == 120, "subtracts the rounded craft cost from vendor proceeds")
  end)

  it("prices individual recipes without profitability or uncertainty filters", function()
    setfenv(1, environment)
    settings.showUncertainOpportunities = false
    local recipe = { outputItemID = 200, recipeKey = "item-200" }
    local opportunity = assert(ns.Opportunities.GetForRecipe(recipe))
    assert.are.equal(-1500, opportunity.profit)
    assert.are.equal(2400, opportunity.buyoutProfit)
    assert.is_true(opportunity.isUncertain)
    assert.same({}, opportunity.sources)
    assert.is_nil(ns.Opportunities.GetForRecipe({ outputItemID = 400, recipeKey = "unknown" }))
  end)

  it("does not substitute a cheaper recipe or its batch size in an individual estimate", function()
    setfenv(1, environment)
    local recipes = {
      {
        recipeKey = "shared",
        outputQuantity = 2,
        reagents = { { itemID = 700, quantity = 1 } },
      },
      {
        outputItemID = 100,
        recipeKey = "alternative",
        outputQuantity = 1,
        reagents = { { itemID = 800, quantity = 1 } },
      },
    }
    ns.RecipeBook.GetRecipes = function(itemID)
      return itemID == 100 and { recipes[1] } or {}
    end
    ns.RecipeBook.GetMaterialRecipes = ns.RecipeBook.GetRecipes
    ns.Database.GetVendorPrice = function() end
    ns.Database.GetLatestBuyout = function(itemID)
      return ({ [100] = 10000, [700] = 4000, [800] = 9000 })[itemID]
    end
    marketValues[700] = { value = 10000 }
    marketValues[800] = { value = 10000 }
    sellPrices[100] = 0
    assert(loadfile("src/CraftingPlanner.lua"))("Arbitrage", ns)
    assert(loadfile("src/Crafting.lua"))("Arbitrage", ns)

    local opportunity = assert(ns.Opportunities.GetForRecipe(recipes[2]))
    assert.are.equal(1, opportunity.outputQuantity)
    assert.are.equal(10000, opportunity.craftCost)
    assert.are.equal(-500, opportunity.profit)
    assert.are.equal(500, opportunity.buyoutProfit)
    assert.are.same({ itemID = 800, quantity = 1, price = 10000, source = "auction" }, opportunity.materials[800])
    local cheapest = ns.Opportunities.Get().items[1]
    assert.are.equal(4500, cheapest.profit)
    assert.are.equal(0.5, cheapest.materials[700].quantity, "keeps the materials for one item")
  end)

  it("rounds per-item and per-craft totals once from exact values", function()
    setfenv(1, environment)
    outputs = { { outputItemID = 900, sources = {} } }
    marketValues[900] = { value = 15, isUncertain = false, reasons = {} }
    -- One reagent costing 7 copper makes 200 items.
    typicalCosts[900] = { cost = 0.035, outputQuantity = 200, isUncertain = false, reasons = {} }
    local opportunity = ns.Opportunities.Get().items[1]
    assert.are.equal(0, opportunity.craftCost)
    assert.are.equal(14, opportunity.profit)
    assert.are.equal(2850, opportunity.perCraft.saleProceeds)
    assert.are.equal(7, opportunity.perCraft.craftCost)
    assert.are.equal(2843, opportunity.perCraft.profit)
  end)

  local function SetUpAlternateRecipes()
    setfenv(1, environment)
    outputs = {
      {
        outputItemID = 700,
        sources = {
          { characterName = "Alt", professionName = "Tailoring", recipeKey = "cheap" },
          { characterName = "Main", professionName = "Leatherworking", recipeKey = "dear" },
        },
      },
    }
    local recipes = {
      { outputItemID = 700, recipeKey = "cheap", outputQuantity = 1, reagents = { { itemID = 701, quantity = 1 } } },
      { outputItemID = 700, recipeKey = "dear", outputQuantity = 1, reagents = { { itemID = 702, quantity = 1 } } },
    }
    ns.RecipeBook.GetRecipes = function(itemID)
      return itemID == 700 and recipes or {}
    end
    ns.RecipeBook.GetMaterialRecipes = ns.RecipeBook.GetRecipes
    ns.Database.GetVendorPrice = function() end
    latestBuyouts = { [700] = 6000, [701] = 9000, [702] = 3000 }
    marketValues[700] = { value = 10000, isUncertain = false, reasons = {} }
    marketValues[701] = { value = 1000 }
    marketValues[702] = { value = 5000 }
    assert(loadfile("src/CraftingPlanner.lua"))("Arbitrage", ns)
    assert(loadfile("src/Crafting.lua"))("Arbitrage", ns)
  end

  it("prices the best recipe the chosen crafter knows when another crafter knows a cheaper one", function()
    setfenv(1, environment)
    SetUpAlternateRecipes()

    local function OnlyItem()
      local result = ns.Opportunities.Get()
      assert.are.equal(1, #result.items)
      local crafters = {}
      for index, source in ipairs(result.items[1].sources) do
        crafters[index] = source.characterName
      end
      return result.items[1], crafters
    end

    local opportunity, crafters = OnlyItem()
    assert.are.equal(1000, opportunity.craftCost)
    assert.are.equal(9000, opportunity.buyoutCraftCost, "prices both costs with the listed crafters' recipe")
    assert.are.same({ "Alt" }, crafters)

    settings.opportunityCrafter = "Main"
    opportunity, crafters = OnlyItem()
    assert.are.equal(5000, opportunity.craftCost)
    assert.are.equal(4500, opportunity.profit)
    assert.are.equal(3000, opportunity.buyoutCraftCost)
    assert.are.same({ "Main" }, crafters)

    settings.opportunityCrafter = ""
    settings.opportunityProfession = "Leatherworking"
    assert.are.equal(5000, OnlyItem().craftCost)

    settings.opportunityProfession = ""
    latestBuyouts[701] = nil
    opportunity = OnlyItem()
    assert.are.equal(1000, opportunity.craftCost)
    assert.is_nil(opportunity.buyoutCraftCost, "does not use historical material prices")

    marketValues[700] = nil
    marketValues[702] = nil
    opportunity, crafters = OnlyItem()
    assert.is_nil(opportunity.profit, "does not use a Buyout as a Market Value sale")
    assert.are.equal(2700, opportunity.buyoutProfit, "a scan can price a craft even without rolling prices")
    assert.are.same({ "Main" }, crafters, "picks the cheapest recipe at Buyout prices when Profit is unknown")
  end)

  it("prices a recipe that gives skill-ups and lists only the crafters who qualify", function()
    setfenv(1, environment)
    SetUpAlternateRecipes()
    local sources = outputs[1].sources
    sources[2].skillUp = { points = 1, difficulty = "optimal" }
    sources[3] = { characterName = "Alt", professionName = "Leatherworking", recipeKey = "dear" }
    settings.minimumSkillUp = "optimal"

    local result = ns.Opportunities.Get()
    assert.are.same({ 700 }, ItemIDs(result))
    local craft = result.items[1]
    assert.are.equal("dear", craft.recipeKey)
    assert.are.equal(5000, craft.craftCost)
    assert.are.equal(3000, craft.buyoutCraftCost)
    assert.are.same({ sources[2] }, craft.sources)

    settings.opportunityProfession = "Leatherworking"
    settings.opportunityCrafter = "Alt"
    assert.are.same({}, ItemIDs(ns.Opportunities.Get()))

    settings.opportunityProfession = "Tailoring"
    settings.opportunityCrafter = "Main"
    assert.are.same({}, ItemIDs(ns.Opportunities.Get()))

    settings.opportunityProfession = "Leatherworking"
    assert.are.same({ 700 }, ItemIDs(ns.Opportunities.Get()))
  end)

  it("keeps the Current vendor sale on an alternate recipe when the cheapest recipe has no Current cost", function()
    setfenv(1, environment)
    SetUpAlternateRecipes()
    latestBuyouts[701] = nil
    sellPrices[700] = 6000
    assert.is_nil(ns.Opportunities.Get().items[1].buyoutProfit)

    settings.minimumSaleRate = 5
    settings.opportunityCrafter = "Main"
    local result = ns.Opportunities.Get()
    assert.are.same({ 700 }, ItemIDs(result))
    local craft = result.items[1]
    assert.are.equal("dear", craft.recipeKey)
    assert.is_true(craft.profitMissesFilters)
    assert.are.equal("vendor", craft.buyoutSaleMethod)
    assert.is_false(craft.buyoutProfitMissesFilters)
  end)

  describe("vendor opportunities", function()
    before_each(function()
      setfenv(1, environment)
      outputs = { { outputItemID = 600, sources = {} } }
      typicalCosts[600] = { cost = 40, outputQuantity = 2, isUncertain = false, reasons = {} }
      minimumCosts[600] = { cost = 30, outputQuantity = 2, isUncertain = false, reasons = {} }
      sellPrices[600] = 50
    end)

    it("prices each crafted item without market data or any Auction House cut", function()
      setfenv(1, environment)
      local result = ns.Opportunities.Get()
      local vendor = result.items[1]
      assert(result.pricedCount == 1 and result.profitableCount == 1, "prices vendor crafts without an output AH price")
      assert(vendor.profit == 10, "evaluates one crafted item without an AH cut")
      assert(vendor.perCraft.saleProceeds == 100 and vendor.perCraft.profit == 20, "totals the full crafted quantity")
      assert(not vendor.isUncertain, "does not require output market data for vendors")
    end)

    it("ignores unused output-market uncertainty but propagates and filters material uncertainty", function()
      setfenv(1, environment)
      marketValues[600] = { value = 51, isUncertain = true, reasons = { "stale output" } }
      settings.showUncertainOpportunities = false
      local vendor = ns.Opportunities.Get().items[1]
      assert(vendor.saleMethod == "vendor", "sells to the vendor")
      assert(#vendor.reasons == 0, "keeps vendor opportunities visible when only the AH output price is uncertain")
      typicalCosts[600].isUncertain = true
      typicalCosts[600].reasons = { "stale materials" }
      assert.is_true(ns.Opportunities.Get().items[1].profitMissesFilters, "lists it for its reliable Buyout Profit")
      minimumCosts[600] = nil
      assert(#ns.Opportunities.Get().items == 0, "still filters vendor crafts with uncertain material costs")
      settings.showUncertainOpportunities = true
      vendor = ns.Opportunities.Get().items[1]
      assert(table.concat(vendor.reasons, ",") == "stale materials", "propagates only relevant vendor uncertainty")
    end)

    it("switches to higher auction proceeds but prefers fixed vendor proceeds on ties", function()
      setfenv(1, environment)
      ns.Opportunities.Get()
      marketValues[600] = { value = 100, isUncertain = false, reasons = {} }
      local auction = ns.Opportunities.Get().items[1]
      assert(auction.saleMethod == "auction" and auction.profit == 55, "keeps AH sales when net proceeds are higher")
      marketValues[600] = { value = 100, isUncertain = true, reasons = { "limited scans" } }
      sellPrices[600] = 95
      local vendor = ns.Opportunities.Get().items[1]
      assert(
        vendor.saleMethod == "vendor" and not vendor.isUncertain,
        "prefers fixed vendor proceeds when net values tie"
      )
    end)

    it("does not price nonsellable items as vendor opportunities", function()
      setfenv(1, environment)
      sellPrices[600] = 0
      minimumCosts[600] = nil
      local result = ns.Opportunities.Get()
      assert(result.pricedCount == 0 and #result.items == 0, "does not price nonsellable items as vendor opportunities")
    end)

    it("deduplicates pending item-data requests, retries failures, and clears completed requests", function()
      setfenv(1, environment)
      sellPrices[600] = nil
      minimumCosts[600] = nil
      local result = ns.Opportunities.Get()
      assert(
        result.pricedCount == 0 and requestedItemIDs[1] == 600,
        "requests uncached sell prices for otherwise priced crafts"
      )
      ns.Opportunities.Get()
      assert(#requestedItemIDs == 1, "does not repeat pending item-data requests")
      assert(not ns.Opportunities.HandleItemInfoReceived(999, true), "ignores unrelated item-data events")
      assert(
        not ns.Opportunities.HandleItemInfoReceived(600, false),
        "does not refresh immediately after a failed request"
      )
      ns.Opportunities.Get()
      assert(#requestedItemIDs == 2, "retries failed price requests on the next evaluation")
      sellPrices[600] = 50
      assert(
        ns.Opportunities.HandleItemInfoReceived(600, true),
        "requests reevaluation when a pending sell price loads"
      )
      assert(ns.Opportunities.Get().items[1].profit == 10, "finds a vendor opportunity after item data arrives")
      assert(not ns.Opportunities.HandleItemInfoReceived(600, true), "clears completed price requests")
    end)
  end)

  describe("disenchanting", function()
    local DUST, ESSENCE = 900, 901
    local disenchantResults

    local function Find(itemID)
      for _, opportunity in ipairs(ns.Opportunities.Get().items) do
        if opportunity.itemID == itemID then
          return opportunity
        end
      end
    end

    before_each(function()
      setfenv(1, environment)
      -- A crafted green that always disenchants into two dust.
      disenchantResults = { [650] = { { itemId = DUST, probability = 100, minQuantity = 2, maxQuantity = 2 } } }
      FakeDisenchantBuddy(disenchantResults)
      ns.RecipeBook.HasEnchanter = function()
        return true
      end
      C_Item.IsItemDataCachedByID = function()
        return true
      end
      outputs[#outputs + 1] = { outputItemID = 650, sources = {} }
      typicalCosts[650] = { cost = 2000, outputQuantity = 1, isUncertain = false, reasons = {} }
      minimumCosts[650] = { cost = 1500, outputQuantity = 1, isUncertain = false, reasons = {} }
      -- The green nets 1,900 at its Typical price and 1,710 at its Current one, and the two dust
      -- 2,850 and 1,900.
      marketValues[650] = { value = 2000, isUncertain = false, reasons = {} }
      latestBuyouts[650] = 1800
      marketValues[DUST] = { value = 1500, isUncertain = false, reasons = {} }
      latestBuyouts[DUST] = 1000
    end)

    it("disenchants a craft when that pays more, at Typical and at Current prices", function()
      setfenv(1, environment)
      local opportunity = Find(650)
      assert.are.same({ "disenchant", 850, false }, {
        opportunity.saleMethod,
        opportunity.profit,
        opportunity.isUncertain,
      })
      assert.are.same({ "disenchant", 400, false }, {
        opportunity.buyoutSaleMethod,
        opportunity.buyoutProfit,
        opportunity.buyoutIsUncertain,
      })
      assert.are.equal(2850, opportunity.perCraft.saleProceeds)
      assert.are.same({ 2850, false }, { opportunity.disenchant, opportunity.disenchantIsUncertain })
      assert.are.same({ 1900, false }, { opportunity.buyoutDisenchant, opportunity.buyoutDisenchantIsUncertain })
      assert.are.equal("auction", Find(100).saleMethod, "leaves crafts that don't disenchant alone")
      assert.is_nil(Find(100).disenchant)
    end)

    it("keeps an Auction House or vendor sale that pays as much, since disenchanting takes another step", function()
      setfenv(1, environment)
      marketValues[650].value = 3000
      assert.are.equal("auction", Find(650).saleMethod)

      sellPrices[650] = 2850
      assert.are.equal("vendor", Find(650).saleMethod)

      sellPrices[650] = nil
      marketValues[650].value = 2999
      assert.are.equal("disenchant", Find(650).saleMethod, "wins once it pays a copper more")
    end)

    it("lists a craft no Auction House has priced when it can be disenchanted", function()
      setfenv(1, environment)
      marketValues[650] = nil
      latestBuyouts[650] = nil
      local opportunity = Find(650)
      assert.are.equal(850, opportunity.profit)
      assert.are.equal(400, opportunity.buyoutProfit)
    end)

    it("makes either profit uncertain with its disenchant, and hides it with uncertain crafts", function()
      setfenv(1, environment)
      table.insert(disenchantResults[650], { itemId = ESSENCE, probability = 20, minQuantity = 1, maxQuantity = 1 })
      marketValues[ESSENCE] = { value = 10, isUncertain = true, reasons = { "fewer than 3 days of scans" } }
      local opportunity = Find(650)
      assert.is_true(opportunity.isUncertain)
      assert.is_true(opportunity.disenchantIsUncertain)
      assert.is_true(opportunity.buyoutDisenchantIsUncertain)
      assert.are.same({ "fewer than 3 days of scans" }, opportunity.reasons)
      assert.is_true(opportunity.buyoutIsUncertain, "the essence has no Current price")
      assert.are.same({ "no price for a disenchant material" }, opportunity.buyoutReasons)

      settings.showUncertainOpportunities = false
      assert.is_nil(Find(650))

      latestBuyouts[ESSENCE] = 10
      opportunity = Find(650)
      assert.is_false(opportunity.buyoutIsUncertain)
      assert.is_true(opportunity.profitMissesFilters, "lists it for its certain Current Profit")
    end)

    it("shows only crafts that sell best disenchanted when that's the chosen sale method", function()
      setfenv(1, environment)
      settings.opportunitySaleMethod = "disenchant"
      assert.are.same({ 650 }, ItemIDs(ns.Opportunities.Get()))
    end)

    it("keeps disenchant sales without an Auction House sale rate", function()
      setfenv(1, environment)
      settings.minimumSaleRate = 5
      local result = ns.Opportunities.Get()
      assert.are.same({ 650 }, ItemIDs(result))
      assert.are.equal("disenchant", result.items[1].saleMethod)
      assert.are.equal("disenchant", result.items[1].buyoutSaleMethod)
    end)
  end)

  describe("unlearned recipes", function()
    local learnable, learnableCalls, pricedRecipeKeys

    before_each(function()
      setfenv(1, environment)
      learnableCalls = 0
      pricedRecipeKeys = {}
      -- Nobody knows a recipe for items 800 or 900. Alt could learn one for each with Alchemy, and
      -- Main a dearer one for 800 with Tailoring. Item 900 has never been on the Auction House.
      learnable = {
        {
          outputItemID = 800,
          sources = {
            { characterName = "Alt", professionName = "Alchemy", recipeKey = "alchemy-800" },
            { characterName = "Main", professionName = "Tailoring", recipeKey = "tailoring-800" },
          },
        },
        {
          outputItemID = 900,
          sources = { { characterName = "Alt", professionName = "Alchemy", recipeKey = "alchemy-900" } },
        },
      }
      local unlearnedRecipes = {
        [800] = {
          { recipeKey = "alchemy-800", outputItemID = 800 },
          { recipeKey = "tailoring-800", outputItemID = 800 },
        },
        [900] = { { recipeKey = "alchemy-900", outputItemID = 900 } },
      }
      local costs = {
        ["alchemy-800"] = 6000,
        ["tailoring-800"] = 8000,
        ["alchemy-900"] = 1000,
      }
      ns.RecipeBook.GetLearnableOutputs = function()
        learnableCalls = learnableCalls + 1
        return learnable
      end
      ns.RecipeBook.GetUnlearnedRecipes = function(itemID)
        return unlearnedRecipes[itemID] or {}
      end
      -- The cheapest of the recipes it's given, at either price.
      ns.Crafting.GetRecipeCosts = function(recipes)
        local cheapest
        local keys = {}
        for _, recipe in ipairs(recipes) do
          keys[#keys + 1] = recipe.recipeKey
          local cost = costs[recipe.recipeKey]
          if cheapest == nil or cost < cheapest.cost then
            cheapest =
              { cost = cost, outputQuantity = 1, recipeKey = recipe.recipeKey, isUncertain = false, reasons = {} }
          end
        end
        pricedRecipeKeys[#pricedRecipeKeys + 1] = keys
        return cheapest, cheapest
      end
      marketValues[800] = { value = 10000, isUncertain = false, reasons = {} }
      sellPrices[900] = 50000
    end)

    it("lists only crafts a character knows by default, without pricing the rest", function()
      setfenv(1, environment)
      assert.are.same({ 100, 200, 250, 260 }, ItemIDs(ns.Opportunities.Get()))
      settings.opportunityRecipes = "known"
      local result = ns.Opportunities.Get()
      assert.are.same({ 100, 200, 250, 260 }, ItemIDs(result))
      assert.are.equal(6, result.totalCount)
      assert.are.equal(0, learnableCalls)
      assert.are.same({}, pricedRecipeKeys)
    end)

    it("adds crafts nobody knows, priced with the cheapest recipe a character could learn", function()
      setfenv(1, environment)
      settings.opportunityRecipes = "all"
      local result = ns.Opportunities.Get()
      assert.are.same({ 100, 200, 250, 260, 800 }, ItemIDs(result))
      assert.are.equal(8, result.totalCount)
      assert.are.equal(5, result.pricedCount)
      assert.are.equal(3, result.profitableCount)

      local unlearned = result.items[5]
      assert.is_true(unlearned.isUnlearned)
      assert.are.equal("alchemy-800", unlearned.recipeKey)
      assert.are.equal(3500, unlearned.profit)
      assert.are.same(
        { { characterName = "Alt", professionName = "Alchemy", recipeKey = "alchemy-800" } },
        unlearned.sources
      )
      assert.is_nil(result.items[1].isUnlearned)

      settings.opportunityRecipes = "unlearned"
      result = ns.Opportunities.Get()
      assert.are.same({ 800 }, ItemIDs(result))
      assert.are.equal(2, result.totalCount)
    end)

    it("needs an Auction House price for an unlearned craft, since some recipes can't be learned", function()
      setfenv(1, environment)
      settings.opportunityRecipes = "unlearned"
      assert.are.same({ 800 }, ItemIDs(ns.Opportunities.Get()), "a vendor price alone isn't enough")
      assert.are.same({ { "alchemy-800", "tailoring-800" } }, pricedRecipeKeys, "doesn't price what it won't list")

      latestBuyouts[900] = 60000
      local unlearned = ns.Opportunities.Get().items[2]
      assert.are.equal(900, unlearned.itemID)
      assert.are.equal("vendor", unlearned.saleMethod, "still sells to a vendor that pays more")
    end)

    it("prices what the chosen crafter or profession could learn", function()
      setfenv(1, environment)
      settings.opportunityRecipes = "unlearned"
      settings.opportunityCrafter = "Main"
      local result = ns.Opportunities.Get()
      local unlearned = result.items[1]
      assert.are.equal("tailoring-800", unlearned.recipeKey)
      assert.are.equal(1500, unlearned.profit)
      assert.are.same(
        { { characterName = "Main", professionName = "Tailoring", recipeKey = "tailoring-800" } },
        unlearned.sources
      )
      assert.are.equal(1, result.pricedCount, "counts before the crafter filter")

      settings.opportunityCrafter = ""
      settings.opportunityProfession = "Alchemy"
      assert.are.equal("alchemy-800", ns.Opportunities.Get().items[1].recipeKey)

      settings.opportunityProfession = "Blacksmithing"
      assert.are.same({}, ItemIDs(ns.Opportunities.Get()))
    end)

    it("excludes unlearned recipes from skill-ups without pricing them twice", function()
      setfenv(1, environment)
      settings.opportunityRecipes = "all"
      settings.minimumSkillUp = "easy"
      outputs[1].sources[1].skillUp = { points = 1, difficulty = "easy" }
      learnable[1].sources[1].skillUp = { points = 1, difficulty = "optimal" }

      local result = ns.Opportunities.Get()
      assert.are.same({ 100 }, ItemIDs(result))
      assert.are.equal(5, result.pricedCount)
      assert.are.same({ { "alchemy-800", "tailoring-800" } }, pricedRecipeKeys)
    end)
  end)
end)
