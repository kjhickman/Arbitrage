local _, ns = ...

ns.Opportunities = {}

---@class ArbitrageCraftTotals
---@field saleProceeds number
---@field craftCost number
---@field profit number

---@alias ArbitrageSaleMethod "auction"|"vendor"|"disenchant"

-- Every craft is priced twice: at Market Value, and at Buyout prices, the cheapest listings in the
-- latest scan. Costs and profits are copper per crafted item; perCraft holds the Market Value totals
-- for one craft of outputQuantity items. A profit is nil when one of its prices is missing, but
-- every listed craft has at least one.
---@class ArbitrageCraftOpportunity : ArbitrageItemTableItem
---@field itemID number
---@field outputQuantity number
---@field recipeKey string? the recipe both costs use
---@field sources ArbitrageRecipeSource[]
---@field craftCost number?
---@field craftCostIsUncertain boolean
---@field materials table<number, ArbitrageCraftingLeaf>? what to buy for one item at Craft Cost
---@field saleMethod ArbitrageSaleMethod? the best sale at Market Value
---@field profit number?
---@field perCraft ArbitrageCraftTotals?
---@field reasons string[] why Profit is uncertain
---@field isUncertain boolean
---@field buyoutCraftCost number?
---@field buyoutMaterials table<number, ArbitrageCraftingLeaf>? what to buy for one item at Buyout Craft Cost
---@field buyoutSaleMethod ArbitrageSaleMethod? the best sale at Buyout prices
---@field buyoutProfit number?
---@field buyoutReasons string[] why Buyout Profit is uncertain, which only a disenchant can make it
---@field buyoutIsUncertain boolean
---@field profitMissesFilters boolean? listed only for its Buyout Profit
---@field buyoutProfitMissesFilters boolean? listed only for its Profit
---@field saleRate number? the share of the item's auctions that sell across the region, from TradeSkillMaster
---@field marketValue number? the item's Market Value, before the AH cut
---@field marketValueIsUncertain boolean
---@field disenchant number? what disenchanting one item is expected to bring at Market Value
---@field disenchantIsUncertain boolean
---@field buyoutDisenchant number? what disenchanting one item is expected to bring at Buyout prices
---@field buyoutDisenchantIsUncertain boolean
---@field buyout number? the item's Buyout, before the AH cut
---@field roi number? Profit as a share of Craft Cost
---@field buyoutRoi number? Buyout Profit as a share of Buyout Craft Cost
---@field isUnlearned boolean? no character knows a recipe for it, so its sources are who could learn one

---@class ArbitrageOpportunityResult
---@field totalCount number
---@field pricedCount number
---@field profitableCount number
---@field items ArbitrageCraftOpportunity[]

-- The faction Auction House cut, shared with every other place that prices an Auction House sale;
-- neutral Auction Houses are not supported.
ns.Opportunities.AUCTION_HOUSE_CUT_RATE = 0.05
local SKILL_UP_RANKS = ns.RecipeBook.SKILL_UP_RANKS
local requestedItems = {}

---@class ArbitrageSourceFilter
---@field profession string empty for any
---@field crafter string empty for any; already resolved from CURRENT_CHARACTER
---@field skillUpRank number zero for any; otherwise the minimum skill-up rank

---@type ArbitrageSourceFilter
local ANY_SOURCE = { profession = "", crafter = "", skillUpRank = 0 }

---@param value number
---@return number
local function Round(value)
  return math.floor(value + 0.5)
end

---@param reasons string[]
---@param additions string[]?
local function AddReasons(reasons, additions)
  for _, addition in ipairs(additions or {}) do
    local found = false
    for _, reason in ipairs(reasons) do
      if reason == addition then
        found = true
        break
      end
    end
    if not found then
      reasons[#reasons + 1] = addition
    end
  end
end

-- Each total is rounded once from exact per-item values, so a craft's totals do not multiply
-- the rounding of a single item by its output quantity.
---@param sale number exact proceeds from selling one item
---@param cost number exact cost to make one item
---@param quantity number
---@return ArbitrageCraftTotals
local function GetTotals(sale, cost, quantity)
  local saleProceeds = math.floor(sale * quantity)
  local craftCost = Round(cost * quantity)
  return {
    saleProceeds = saleProceeds,
    craftCost = craftCost,
    profit = saleProceeds - craftCost,
  }
end

---@param sources ArbitrageRecipeSource[]
---@param recipeKey string?
---@return ArbitrageRecipeSource[]
local function GetRecipeSources(sources, recipeKey)
  local selected = {}
  for _, source in ipairs(sources) do
    if recipeKey == nil or source.recipeKey == recipeKey then
      selected[#selected + 1] = source
    end
  end
  return selected
end

-- A vendor's fixed price wins a tie with the Auction House. Disenchanting wins only when it pays
-- more than both, since it takes another step and what it yields varies.
---@param auctionSale number? exact net proceeds
---@param vendorSale number?
---@param disenchantSale number? exact expected net proceeds
---@return number?, ArbitrageSaleMethod
function ns.Opportunities.BestSale(auctionSale, vendorSale, disenchantSale)
  local sale, method = auctionSale, "auction"
  if vendorSale and (auctionSale == nil or vendorSale >= math.floor(auctionSale)) then
    sale, method = vendorSale, "vendor"
  end
  if disenchantSale and (sale == nil or math.floor(disenchantSale) > math.floor(sale)) then
    return disenchantSale, "disenchant"
  end
  return sale, method
end

---@param plan ArbitrageCraftingCostResult?
---@return ArbitrageCraftingPlan?
local function Usable(plan)
  if plan and not plan.isUnknown and type(plan.outputQuantity) == "number" then
    ---@cast plan ArbitrageCraftingPlan
    return plan
  end
  return nil
end

---@param output ArbitrageCraftableOutput
---@param recipes ArbitrageStoredRecipe[]? priced instead of the recipe book's, which still make the materials
---@param recipeKeys table<string, true>? without recipes, the recipe book's to choose from; nil for any
---@param unlearned boolean? no character has learned the recipes; the output's sources could
---@return ArbitrageCraftOpportunity?, boolean? hasNonAuctionSale even when the recipe has no cost at that price
local function BuildOpportunity(output, recipes, recipeKeys, unlearned)
  local itemID = output.outputItemID
  if ns.Database.IsIgnoredItem(itemID) then
    return nil
  end
  local marketValue = ns.RollingMarketValue.Get({ tostring(itemID) })
  local buyout = ns.Database.GetLatestBuyout(itemID)
  -- Profession windows also list recipes nobody can learn, such as the other faction's or retired
  -- ones. Their items rarely reach the Auction House, so an unlearned craft needs a price there.
  if unlearned and marketValue == nil and buyout == nil then
    return nil
  end

  local costPlan, buyoutCost
  if recipes then
    costPlan, buyoutCost = ns.Crafting.GetRecipeCosts(recipes)
  else
    costPlan = ns.Crafting.GetCostForItemID(itemID, recipeKeys)
  end
  costPlan = Usable(costPlan)

  local sellPrice = ns.Vendor.GetSellPrice(itemID)
  local vendorSale = sellPrice and sellPrice > 0 and sellPrice or nil
  local netRate = 1 - ns.Opportunities.AUCTION_HOUSE_CUT_RATE
  local auctionSale = marketValue and marketValue.value * netRate
  local disenchant = ns.Disenchant.GetValue(itemID)
  local buyoutDisenchant = ns.Disenchant.GetValue(itemID, true)
  local sale, saleMethod = ns.Opportunities.BestSale(auctionSale, vendorSale, disenchant and disenchant.value)
  local buyoutSale, buyoutSaleMethod =
    ns.Opportunities.BestSale(buyout and buyout * netRate, vendorSale, buyoutDisenchant and buyoutDisenchant.value)

  -- Profit needs a sale as well as a cost. When it has both, Buyout Craft Cost uses the same recipe,
  -- so the crafters listed make the item at either price; otherwise it picks its own cheapest.
  local plan = sale and costPlan or nil
  local buyoutPlan
  if recipes then
    buyoutPlan = Usable(buyoutCost)
  else
    local buyoutKeys = plan and plan.recipeKey and { [plan.recipeKey] = true } or recipeKeys
    buyoutPlan = Usable(ns.Crafting.GetScanCostForItemID(itemID, buyoutKeys))
  end
  if sellPrice == nil and (costPlan or buyoutPlan) and not requestedItems[itemID] then
    requestedItems[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
  local anyPlan = plan or buyoutPlan
  if not plan and not (buyoutPlan and buyoutSale) then
    return nil
  end
  ---@cast anyPlan ArbitrageCraftingPlan

  ---@type ArbitrageCraftOpportunity
  local _, saleRate = ns.Database.GetSales(itemID)
  local opportunity = {
    itemID = itemID,
    outputQuantity = anyPlan.outputQuantity,
    recipeKey = anyPlan.recipeKey,
    sources = GetRecipeSources(output.sources, anyPlan.recipeKey),
    craftCost = plan and Round(plan.cost),
    craftCostIsUncertain = plan ~= nil and plan.isUncertain,
    materials = plan and plan.leaves,
    reasons = {},
    isUncertain = false,
    buyoutCraftCost = buyoutPlan and Round(buyoutPlan.cost),
    buyoutMaterials = buyoutPlan and buyoutPlan.leaves,
    buyoutReasons = {},
    buyoutIsUncertain = false,
    saleRate = saleRate,
    marketValue = marketValue and marketValue.value,
    marketValueIsUncertain = marketValue ~= nil and marketValue.isUncertain == true,
    disenchant = disenchant and disenchant.value,
    disenchantIsUncertain = disenchant ~= nil and disenchant.isUncertain,
    buyoutDisenchant = buyoutDisenchant and buyoutDisenchant.value,
    buyoutDisenchantIsUncertain = buyoutDisenchant ~= nil and buyoutDisenchant.isUncertain,
    buyout = buyout,
    isUnlearned = unlearned,
  }

  if plan and sale then
    if saleMethod == "auction" and marketValue then
      AddReasons(opportunity.reasons, marketValue.reasons)
    elseif saleMethod == "disenchant" and disenchant then
      AddReasons(opportunity.reasons, disenchant.reasons)
    end
    AddReasons(opportunity.reasons, plan.reasons)
    opportunity.isUncertain = #opportunity.reasons > 0
    opportunity.saleMethod = saleMethod
    opportunity.profit = GetTotals(sale, plan.cost, 1).profit
    opportunity.perCraft = GetTotals(sale, plan.cost, plan.outputQuantity)
    -- Of the costs and profits the table shows, so it reads as their ratio.
    if opportunity.craftCost > 0 then
      opportunity.roi = opportunity.profit / opportunity.craftCost
    end
  end

  if buyoutPlan and buyoutSale then
    -- Buyout prices are plain listings, so only a disenchant missing one makes Buyout Profit uncertain.
    if buyoutSaleMethod == "disenchant" and buyoutDisenchant then
      AddReasons(opportunity.buyoutReasons, buyoutDisenchant.reasons)
      opportunity.buyoutIsUncertain = buyoutDisenchant.isUncertain
    end
    opportunity.buyoutSaleMethod = buyoutSaleMethod
    opportunity.buyoutProfit = GetTotals(buyoutSale, buyoutPlan.cost, 1).profit
    if opportunity.buyoutCraftCost > 0 then
      opportunity.buyoutRoi = opportunity.buyoutProfit / opportunity.buyoutCraftCost
    end
  end

  return opportunity, saleMethod ~= "auction" or buyoutSaleMethod ~= "auction"
end

---@param itemID number
---@param success boolean
---@return boolean
function ns.Opportunities.HandleItemInfoReceived(itemID, success)
  if not requestedItems[itemID] then
    return false
  end
  requestedItems[itemID] = nil
  return success
end

---@param source ArbitrageRecipeSource
---@param sourceFilter ArbitrageSourceFilter
---@return boolean
local function MatchesSource(source, sourceFilter)
  local skillUp = source.skillUp
  return (sourceFilter.profession == "" or source.professionName == sourceFilter.profession)
    and (sourceFilter.crafter == "" or source.characterName == sourceFilter.crafter)
    and (
      sourceFilter.skillUpRank == 0
      or (skillUp ~= nil and (SKILL_UP_RANKS[skillUp.difficulty] or 0) >= sourceFilter.skillUpRank)
    )
end

---@param output ArbitrageCraftableOutput
---@param sourceFilter ArbitrageSourceFilter
---@param unlearned boolean the output's sources could learn its recipes rather than know them
---@return ArbitrageCraftOpportunity?, boolean?
local function BuildEligibleOpportunity(output, sourceFilter, unlearned)
  local sources = {}
  local recipeKeys = {}
  for _, source in ipairs(output.sources) do
    if MatchesSource(source, sourceFilter) then
      sources[#sources + 1] = source
      recipeKeys[source.recipeKey] = true
    end
  end
  if #sources == 0 then
    return nil
  end

  local eligible = { outputItemID = output.outputItemID, sources = sources }
  if not unlearned then
    return BuildOpportunity(eligible, nil, recipeKeys)
  end
  local recipes = {}
  for _, recipe in ipairs(ns.RecipeBook.GetUnlearnedRecipes(output.outputItemID)) do
    if recipeKeys[recipe.recipeKey] then
      recipes[#recipes + 1] = recipe
    end
  end
  if #recipes > 0 then
    return BuildOpportunity(eligible, recipes, nil, true)
  end
  return nil
end

---@param profit number copper
---@param craftCost number copper
---@param minimumRoi number whole percent; zero for none
---@return boolean
local function MeetsRoi(profit, craftCost, minimumRoi)
  if minimumRoi <= 0 then
    return true
  end
  if craftCost <= 0 then
    return profit > 0
  end
  return profit * 100 >= minimumRoi * craftCost
end

---@param saleRate number? 0..1
---@param minimumSaleRate number whole percent; zero for none
---@return boolean
local function SellsOftenEnough(saleRate, minimumSaleRate)
  return minimumSaleRate <= 0 or (saleRate ~= nil and saleRate >= minimumSaleRate / 100)
end

---@param saleRate number?
---@param method ArbitrageSaleMethod?
---@param minimumSaleRate number
---@return boolean
local function MeetsSaleRate(saleRate, method, minimumSaleRate)
  return minimumSaleRate <= 0 or method ~= "auction" or SellsOftenEnough(saleRate, minimumSaleRate)
end

-- A craft is listed when either profit passes every filter and each profit with a minimum does, so
-- a minimum is only met by a profit the other filters keep. A profit that misses is grayed in the table.
-- Known crafts are ones any character knows a recipe for; unlearned ones are those none do yet.
---@return ArbitrageOpportunityResult
function ns.Opportunities.Get()
  local recipesFilter = ns.Config.Get("opportunityRecipes")
  local showUncertain = ns.Config.Get("showUncertainOpportunities")
  local profession = ns.Config.Get("opportunityProfession")
  local crafter = ns.Config.Get("opportunityCrafter")
  if crafter == ns.Config.CURRENT_CHARACTER then
    crafter = ns.Realm.GetCharacterName() or ""
  end
  local saleMethod = ns.Config.Get("opportunitySaleMethod")
  local minimumTypicalProfit = ns.Config.Get("minimumTypicalProfit")
  local minimumCurrentProfit = ns.Config.Get("minimumCurrentProfit")
  local minimumRoi = ns.Config.Get("minimumRoi")
  local minimumSaleRate = ns.Config.Get("minimumSaleRate")
  local minimumSkillUp = ns.Config.Get("minimumSkillUp")
  ---@type ArbitrageSourceFilter
  local sourceFilter = { profession = profession, crafter = crafter, skillUpRank = SKILL_UP_RANKS[minimumSkillUp] or 0 }
  local narrowsSources = profession ~= "" or crafter ~= "" or sourceFilter.skillUpRank > 0
  local items = {}
  local totalCount = 0
  local pricedCount = 0
  local profitableCount = 0

  ---@param profit number?
  ---@param craftCost number?
  ---@param isUncertain boolean
  ---@param method ArbitrageSaleMethod?
  ---@param minimum number zero for none
  ---@param saleRate number?
  ---@return boolean
  local function Qualifies(profit, craftCost, isUncertain, method, minimum, saleRate)
    if profit == nil then
      return false
    end
    ---@cast craftCost number
    return (showUncertain or not isUncertain)
      and (saleMethod == "" or method == saleMethod)
      and (minimum <= 0 or profit >= minimum)
      and MeetsRoi(profit, craftCost, minimumRoi)
      and MeetsSaleRate(saleRate, method, minimumSaleRate)
  end

  ---@param output ArbitrageCraftableOutput
  ---@param unlearned boolean
  local function Consider(output, unlearned)
    totalCount = totalCount + 1
    local opportunity, hasNonAuctionSale
    if unlearned then
      opportunity, hasNonAuctionSale = BuildEligibleOpportunity(output, ANY_SOURCE, true)
    else
      opportunity, hasNonAuctionSale = BuildOpportunity(output)
    end
    if not opportunity then
      return
    end
    pricedCount = pricedCount + 1
    if (opportunity.profit or 0) > 0 or (opportunity.buyoutProfit or 0) > 0 then
      profitableCount = profitableCount + 1
    end
    if
      minimumSaleRate > 0
      and not hasNonAuctionSale
      and not SellsOftenEnough(opportunity.saleRate, minimumSaleRate)
    then
      return
    end
    if unlearned and sourceFilter.skillUpRank > 0 then
      return
    end
    if narrowsSources then
      opportunity = BuildEligibleOpportunity(output, sourceFilter, unlearned)
    end
    if opportunity then
      local profitQualifies = Qualifies(
        opportunity.profit,
        opportunity.craftCost,
        opportunity.isUncertain,
        opportunity.saleMethod,
        minimumTypicalProfit,
        opportunity.saleRate
      )
      local buyoutQualifies = Qualifies(
        opportunity.buyoutProfit,
        opportunity.buyoutCraftCost,
        opportunity.buyoutIsUncertain,
        opportunity.buyoutSaleMethod,
        minimumCurrentProfit,
        opportunity.saleRate
      )
      if
        (profitQualifies or buyoutQualifies)
        and (profitQualifies or minimumTypicalProfit <= 0)
        and (buyoutQualifies or minimumCurrentProfit <= 0)
      then
        opportunity.profitMissesFilters = opportunity.profit ~= nil and not profitQualifies
        opportunity.buyoutProfitMissesFilters = opportunity.buyoutProfit ~= nil and not buyoutQualifies
        items[#items + 1] = opportunity
      end
    end
  end

  if recipesFilter ~= "unlearned" then
    for _, output in ipairs(ns.RecipeBook.GetCraftableOutputs()) do
      Consider(output, false)
    end
  end
  if recipesFilter == "all" or recipesFilter == "unlearned" then
    for _, output in ipairs(ns.RecipeBook.GetLearnableOutputs()) do
      Consider(output, true)
    end
  end

  return {
    totalCount = totalCount,
    pricedCount = pricedCount,
    profitableCount = profitableCount,
    items = items,
  }
end

-- Prices one recipe for the profession, trainer, and What's Training windows, which need its Profit.
---@param recipe ArbitrageStoredRecipe
---@return ArbitrageCraftOpportunity?
function ns.Opportunities.GetForRecipe(recipe)
  local opportunity = BuildOpportunity({ outputItemID = recipe.outputItemID, sources = {} }, { recipe })
  return opportunity and opportunity.profit and opportunity or nil
end
