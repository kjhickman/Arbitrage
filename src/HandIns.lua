local _, ns = ...

ns.HandIns = {}

---@alias ArbitrageHandInKind "crate"|"writ"

---@class ArbitrageHandIn
---@field itemID number
---@field reward number
---@field coin number copper the crate pays or the writ's Coin Pouch pays on average
---@field questID number? the one-time quest for a writ
---@field fills ArbitrageStoredRecipe[] includes the container so the shopping list counts it
---@field priced ArbitrageStoredRecipe[] leaves out the container so one nobody lists can still be priced to fill

---@class ArbitrageHandInPrice
---@field fill ArbitrageCraftingPlan? the cheapest fill
---@field material ArbitrageRecipeReagent? what fills it and how many
---@field container number? the price of the unfilled item
---@field fillPerReward number?
---@field buyAndFillPerReward number?
---@field isUncertain boolean
---@field reasons string[]

---@class ArbitrageHandInPrices
---@field reward number
---@field coin number
---@field questID number?
---@field typical ArbitrageHandInPrice
---@field current ArbitrageHandInPrice

-- Handing a crate in also pays coin, 50 copper per Favor in every report on Wowhead: 2s 50c for a
-- white Apprentice crate, 10s for a green Journeyman one, 15s for a green Expert one.
local COPPER_PER_FAVOR = 50

-- Reputation comes from Blizzard's December 8, 2026 hotfix notes. Coin is an estimate in copper:
-- the pre-hotfix Wowhead Looter averages for Coin Pouches 284584, 284585, and 284586, scaled by how
-- much that hotfix raised each pouch's maximum (2x, 2.5x, and 3x).
---@type table<ArbitrageWritTier, { reputation: number, coin: number }>
local WRIT_TIERS = {
  journeyman = { reputation = 175, coin = 6992 },
  expert = { reputation = 225, coin = 18745 },
  artisan = { reputation = 300, coin = 45057 },
}

---@type table<number, ArbitrageHandIn>?
local byItemID
---@type table<ArbitrageHandInKind, number[]>
local itemIDsByKind = {}

-- Price the fill alone so a missing price for the empty item doesn't hide the cost to fill it.
---@param itemID number
---@param recipeKey string
---@param materialID number
---@param quantity number
---@return ArbitrageStoredRecipe fill, ArbitrageStoredRecipe priced
local function Fill(itemID, recipeKey, materialID, quantity)
  local material = { itemID = materialID, quantity = quantity }
  local fill = {
    recipeKey = recipeKey,
    outputItemID = itemID,
    outputQuantity = 1,
    reagents = { { itemID = itemID, quantity = 1 }, material },
  }
  local priced = { recipeKey = recipeKey, outputItemID = itemID, outputQuantity = 1, reagents = { material } }
  return fill, priced
end

-- Keep each bundle's recipe key so crates already on the Shopping List can still be filled.
---@param itemID number
---@param crate ArbitrageWaylaidCrate
---@return ArbitrageHandIn
local function CrateHandIn(itemID, crate)
  local fills, priced = {}, {}
  for index, bundle in ipairs(crate.bundles) do
    local materialID, quantity = bundle[1], bundle[2]
    fills[index], priced[index] = Fill(itemID, "waylaid:" .. itemID .. ":" .. materialID, materialID, quantity)
  end
  return {
    itemID = itemID,
    reward = crate.favor,
    coin = crate.favor * COPPER_PER_FAVOR,
    fills = fills,
    priced = priced,
  }
end

-- Every writ in a tier pays the same kind of Coin Pouch.
---@param itemID number
---@param writ ArbitrageCraftsmansWrit
---@return ArbitrageHandIn
local function WritHandIn(itemID, writ)
  local tier = assert(WRIT_TIERS[writ.tier], "Writ needs a known tier")
  local fill, priced = Fill(itemID, "writ:" .. itemID, writ.itemID, writ.quantity)
  return {
    itemID = itemID,
    reward = tier.reputation,
    coin = tier.coin,
    questID = writ.questID,
    fills = { fill },
    priced = { priced },
  }
end

-- Build on first use so logging in needn't build recipes for the hand-in tabs.
---@return table<number, ArbitrageHandIn>
local function Build()
  if byItemID then
    return byItemID
  end

  local handIns = {}
  -- One index for the Shopping List, which can hold either kind, and each kind's IDs for its tab.
  ---@generic Entry
  ---@param catalog table<number, Entry>
  ---@param Adapt fun(itemID: number, entry: Entry): ArbitrageHandIn
  ---@return number[]
  local function Index(catalog, Adapt)
    local ids = {}
    for itemID, data in pairs(catalog) do
      handIns[itemID] = Adapt(itemID, data)
      ids[#ids + 1] = itemID
    end
    table.sort(ids)
    return ids
  end
  itemIDsByKind.crate = Index(ns.WaylaidCrates, CrateHandIn)
  itemIDsByKind.writ = Index(ns.CraftsmansWrits, WritHandIn)
  byItemID = handIns
  return handIns
end

-- A price estimate can have the same caveat for both the empty item and what fills it.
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

-- A saved recipe key must belong to the item on that Shopping List line.
---@param handIn ArbitrageHandIn
---@param recipeKey string
---@return ArbitrageStoredRecipe?
local function FindFill(handIn, recipeKey)
  for _, recipe in ipairs(handIn.fills) do
    if recipe.recipeKey == recipeKey then
      return recipe
    end
  end
end

-- Keep negative prices so fills that earn coin sort ahead of fills that cost coin.
---@param handIn ArbitrageHandIn
---@param plan ArbitrageCraftingCostResult?
---@param containerPrice number?
---@param containerReasons string[]?
---@return ArbitrageHandInPrice
local function PriceWith(handIn, plan, containerPrice, containerReasons)
  local reasons = {}
  local fill
  if plan and not plan.isUnknown then
    ---@cast plan ArbitrageCraftingPlan
    fill = plan
    AddReasons(reasons, plan.reasons)
  end
  AddReasons(reasons, containerReasons)

  return {
    fill = fill,
    material = fill and assert(FindFill(handIn, fill.recipeKey)).reagents[2],
    container = containerPrice,
    fillPerReward = fill and (fill.cost - handIn.coin) / handIn.reward,
    buyAndFillPerReward = fill and containerPrice and (containerPrice + fill.cost - handIn.coin) / handIn.reward,
    isUncertain = #reasons > 0,
    reasons = reasons,
  }
end

-- Give each tab all its crate or writ IDs in a fixed order.
---@param kind ArbitrageHandInKind
---@return number[]
function ns.HandIns.GetItemIDs(kind)
  Build()
  return itemIDsByKind[kind]
end

-- What a crate or writ costs to fill, and to buy and fill, for each Favor or reputation at
-- Typical and Current prices, less the coin it pays. Nil for any other item.
---@param itemID number
---@return ArbitrageHandInPrices?
function ns.HandIns.Price(itemID)
  local handIn = Build()[itemID]
  if not handIn then
    return nil
  end

  local typicalPlan, currentPlan = ns.Crafting.GetRecipeCosts(handIn.priced)
  local typical = ns.RollingMarketValue.Get({ tostring(itemID) })
  return {
    reward = handIn.reward,
    coin = handIn.coin,
    questID = handIn.questID,
    typical = PriceWith(handIn, typicalPlan, typical and typical.value, typical and typical.reasons),
    current = PriceWith(handIn, currentPlan, ns.Database.GetLatestBuyout(itemID)),
  }
end

-- The Shopping List needs a craft that takes the empty crate or writ as well as what fills it.
---@param itemID number
---@param recipeKey string
---@return ArbitrageStoredRecipe?
function ns.HandIns.GetFillRecipe(itemID, recipeKey)
  local handIn = Build()[itemID]
  return handIn and FindFill(handIn, recipeKey)
end
