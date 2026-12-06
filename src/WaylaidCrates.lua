local _, ns = ...

ns.WaylaidCrates = {}

---@class ArbitrageWaylaidCrate
---@field favor number Merchant's Favor for handing in the filled crate
---@field bundles number[][] { materialItemID, quantity } pairs, any one of which fills the crate

-- Every Waylaid Crate, by item ID. The bundles come from the crates' tooltips in game data 1.60.1,
-- by way of outof.games. The Favor comes from players' reports: white crates of gathered goods pay
-- 5, 10, 15 and 20 from Apprentice to Artisan, and green crates of crafted goods twice that.
---@type table<number, ArbitrageWaylaidCrate>
local CRATES = {
  [248682] = { favor = 5, bundles = { { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } } }, -- Apprentice Herbs
  [248683] = { favor = 5, bundles = { { 2770, 20 }, { 2771, 20 } } }, -- Apprentice Ore
  [248684] = { favor = 5, bundles = { { 2589, 40 }, { 2318, 20 } } }, -- Apprentice Textiles
  [248685] = { favor = 5, bundles = { { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } } }, -- Apprentice Curiosities
  [248686] = { favor = 10, bundles = { { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } } }, -- Journeyman Herbs
  [248687] = { favor = 10, bundles = { { 2775, 10 }, { 2772, 20 } } }, -- Journeyman Ore
  [248688] = { favor = 10, bundles = { { 2592, 20 }, { 4306, 40 }, { 2319, 20 } } }, -- Journeyman Textiles
  [248689] = { favor = 10, bundles = { { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } } }, -- Journeyman Curiosities
  [248690] = { favor = 15, bundles = { { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } } }, -- Earthly Expert Herbs
  [248691] = { favor = 15, bundles = { { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } } }, -- Flowering Expert Herbs
  [248692] = { favor = 15, bundles = { { 2776, 10 }, { 3858, 20 } } }, -- Expert Ore
  [248693] = { favor = 15, bundles = { { 4338, 40 }, { 4234, 20 } } }, -- Expert Textiles
  [248694] = { favor = 15, bundles = { { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } } }, -- Expert Curiosities
  [248695] = {
    favor = 20,
    bundles = { { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } },
  }, -- Earthly Artisan Herbs
  [248696] = {
    favor = 20,
    bundles = { { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } },
  }, -- Flowering Artisan Herbs
  [248697] = { favor = 20, bundles = { { 7911, 10 }, { 10620, 20 }, { 11370, 20 } } }, -- Artisan Ore
  [248698] = { favor = 20, bundles = { { 14047, 40 }, { 4304, 20 }, { 8170, 20 } } }, -- Artisan Textiles
  [248699] = {
    favor = 20,
    bundles = { { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } },
  }, -- Artisan Curiosities
  [248702] = { favor = 10, bundles = { { 4231, 2 }, { 2996, 20 } } }, -- Apprentice Fabrics
  [248703] = { favor = 10, bundles = { { 2840, 20 }, { 3576, 20 }, { 2841, 10 } } }, -- Apprentice Ingots
  [248704] = { favor = 10, bundles = { { 4359, 16 }, { 4361, 16 }, { 4363, 4 } } }, -- Apprentice Parts
  [248705] = { favor = 20, bundles = { { 2997, 6 }, { 4305, 10 }, { 4233, 2 } } }, -- Journeyman Fabrics
  [248706] = { favor = 20, bundles = { { 2842, 10 }, { 3575, 20 } } }, -- Journeyman Ingots
  [248707] = { favor = 20, bundles = { { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } } }, -- Journeyman Parts
  [248708] = { favor = 30, bundles = { { 4339, 8 }, { 4236, 2 } } }, -- Expert Fabrics
  [248709] = { favor = 30, bundles = { { 3860, 20 }, { 3859, 15 }, { 3577, 10 } } }, -- Expert Ingots
  [248710] = { favor = 30, bundles = { { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } } }, -- Expert Parts
  [248711] = { favor = 40, bundles = { { 14048, 8 }, { 8172, 2 } } }, -- Artisan Fabrics
  [248712] = { favor = 40, bundles = { { 11371, 2 }, { 6037, 10 }, { 12359, 20 } } }, -- Artisan Ingots
  [248713] = { favor = 40, bundles = { { 15994, 5 }, { 18631, 5 }, { 16000, 2 } } }, -- Artisan Parts
}

-- Handing a crate in also pays coin, 50 copper per Favor in every report on Wowhead: 2s 50c for a
-- white Apprentice crate, 10s for a green Journeyman one, 15s for a green Expert one.
local COPPER_PER_FAVOR = 50

---@class ArbitrageWaylaidCratePrice
---@field fill ArbitrageCraftingPlan? the cheapest bundle: its recipeKey names it, and its leaves are what to buy
---@field bundle ArbitrageRecipeReagent? the cheapest bundle's material and how many it takes
---@field crate number? what the empty crate itself costs
---@field fillPerFavor number? when you already have the crate, less the coin the hand-in pays; below zero when the coin covers it
---@field buyAndFillPerFavor number? less the coin the hand-in pays
---@field isUncertain boolean
---@field reasons string[]

---@class ArbitrageWaylaidCratePrices
---@field favor number
---@field coin number what handing it in pays
---@field typical ArbitrageWaylaidCratePrice
---@field current ArbitrageWaylaidCratePrice

-- Each bundle as a recipe that fills the crate from the bundle alone, so the crafting planner picks
-- the cheapest bundle and makes or buys each material the way it does for any craft. A crate nobody
-- lists can still be priced to fill.
---@type table<number, ArbitrageStoredRecipe[]>
local bundleRecipes = {}
-- The same, by recipe key, with the empty crate among the materials, as the shopping list fills it.
-- The bundle's material comes second.
---@type table<string, ArbitrageStoredRecipe>
local fillRecipes = {}

---@param itemID number a crate
---@return ArbitrageStoredRecipe[]
local function BundleRecipesFor(itemID)
  local recipes = bundleRecipes[itemID]
  if recipes == nil then
    recipes = {}
    for _, bundle in ipairs(CRATES[itemID].bundles) do
      local recipeKey = "waylaid:" .. itemID .. ":" .. bundle[1]
      local material = { itemID = bundle[1], quantity = bundle[2] }
      recipes[#recipes + 1] =
        { recipeKey = recipeKey, outputItemID = itemID, outputQuantity = 1, reagents = { material } }
      fillRecipes[recipeKey] = {
        recipeKey = recipeKey,
        outputItemID = itemID,
        outputQuantity = 1,
        reagents = { { itemID = itemID, quantity = 1 }, material },
      }
    end
    bundleRecipes[itemID] = recipes
  end
  return recipes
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

---@param crate ArbitrageWaylaidCrate
---@param plan ArbitrageCraftingCostResult?
---@param cratePrice number?
---@param crateReasons string[]?
---@return ArbitrageWaylaidCratePrice
local function PriceWith(crate, plan, cratePrice, crateReasons)
  local reasons = {}
  local fill
  if plan and not plan.isUnknown then
    ---@cast plan ArbitrageCraftingPlan
    fill = plan
    AddReasons(reasons, plan.reasons)
  end
  AddReasons(reasons, crateReasons)

  return {
    fill = fill,
    bundle = fill and fillRecipes[fill.recipeKey].reagents[2],
    crate = cratePrice,
    fillPerFavor = fill and fill.cost / crate.favor - COPPER_PER_FAVOR,
    buyAndFillPerFavor = fill and cratePrice and (cratePrice + fill.cost) / crate.favor - COPPER_PER_FAVOR,
    isUncertain = #reasons > 0,
    reasons = reasons,
  }
end

-- Filling the crate with one bundle, as a craft the shopping list can hold: it takes the empty crate
-- and the bundle's material. Nil when the key names no bundle of that crate.
---@param itemID number
---@param recipeKey string
---@return ArbitrageStoredRecipe?
function ns.WaylaidCrates.GetFillRecipe(itemID, recipeKey)
  if CRATES[itemID] == nil then
    return nil
  end
  BundleRecipesFor(itemID)
  local recipe = fillRecipes[recipeKey]
  if recipe and recipe.outputItemID == itemID then
    return recipe
  end
end

-- The item IDs of every crate, in a fixed order.
---@return number[]
function ns.WaylaidCrates.GetItemIDs()
  local itemIDs = {}
  for itemID in pairs(CRATES) do
    itemIDs[#itemIDs + 1] = itemID
  end
  table.sort(itemIDs)
  return itemIDs
end

-- What a crate costs to fill, and to buy and fill, per Merchant's Favor after the coin its hand-in
-- pays, at Typical prices and at Current ones. Nil for an item that isn't a crate.
---@param itemID number
---@return ArbitrageWaylaidCratePrices?
function ns.WaylaidCrates.Price(itemID)
  local crate = CRATES[itemID]
  if crate == nil then
    return nil
  end

  local typicalPlan, currentPlan = ns.Crafting.GetRecipeCosts(BundleRecipesFor(itemID))
  local typicalCrate = ns.RollingMarketValue.Get({ tostring(itemID) })
  return {
    favor = crate.favor,
    coin = crate.favor * COPPER_PER_FAVOR,
    typical = PriceWith(crate, typicalPlan, typicalCrate and typicalCrate.value, typicalCrate and typicalCrate.reasons),
    current = PriceWith(crate, currentPlan, ns.Database.GetLatestBuyout(itemID)),
  }
end
