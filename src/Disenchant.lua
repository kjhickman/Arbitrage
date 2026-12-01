local addonName, ns = ...

ns.Disenchant = {}

-- An outcome rarer than this, in percent, counts as nothing without a price and doesn't make the
-- value uncertain, so a rare item's 0.5% chance at a Nexus Crystal doesn't mark every rare.
local MINOR_CHANCE = 1
local MISSING_PRICE_REASON = "no price for a disenchant material"

---@class ArbitrageDisenchantResult
---@field itemId number
---@field probability number percent
---@field minQuantity number
---@field maxQuantity number

---@class ArbitrageDisenchantOutcome
---@field itemID number
---@field chance number percent
---@field minQuantity number
---@field maxQuantity number
---@field value number? exact copper the outcome adds to the expected value; nil without a price

---@class ArbitrageDisenchantValue
---@field value number exact copper that disenchanting one item is expected to bring
---@field isUncertain boolean
---@field reasons string[]
---@field outcomes ArbitrageDisenchantOutcome[] in Disenchant Buddy's order

-- What Disenchant Buddy says each item disenchants into, or false for nothing, which can't change
-- while the game runs. It says nothing of an item the game hasn't loaded yet, so that waits.
---@type table<number, ArbitrageDisenchantResult[]|false>
local resultsByItem = {}

-- Disenchant Buddy's API, which it has from version 2.10.0.
local function GetAPI()
  local api = DisenchantBuddy and DisenchantBuddy.API and DisenchantBuddy.API.v1
  return api and api.GetDisenchantResults and api or nil
end

-- Disenchanting is a sale only with Disenchant Buddy to say what an item disenchants into, and a
-- character on the realm with Enchanting to do it, who can be mailed the item.
---@return boolean
function ns.Disenchant.IsAvailable()
  return GetAPI() ~= nil and ns.RecipeBook.HasEnchanter()
end

---@param itemID number
---@return ArbitrageDisenchantResult[]?
local function GetResults(itemID)
  local results = resultsByItem[itemID]
  if results == nil then
    -- Another addon's error shouldn't stop Arbitrage pricing everything else.
    local succeeded, found = pcall(GetAPI().GetDisenchantResults, addonName, itemID)
    if succeeded and type(found) == "table" and #found > 0 then
      results = found
    elseif succeeded and C_Item.IsItemDataCachedByID(itemID) then
      results = false
    end
    resultsByItem[itemID] = results
  end
  return results or nil
end

---@param reasons string[]
---@param reason string
local function AddReason(reasons, reason)
  for _, existing in ipairs(reasons) do
    if existing == reason then
      return
    end
  end
  reasons[#reasons + 1] = reason
end

-- What one of a material sells for, as a craft sells: at the Auction House after the cut, or to a
-- vendor when that pays more. With the Typical price it uses, when the sale does.
---@param itemID number
---@param atCurrent boolean?
---@return number?, ArbitrageMarketValueResult?
local function SalePrice(itemID, atCurrent)
  local typical, auctionPrice
  if atCurrent then
    auctionPrice = ns.Database.GetLatestBuyout(itemID)
  else
    typical = ns.RollingMarketValue.Get({ tostring(itemID) })
    auctionPrice = typical and typical.value
  end
  local sellPrice = ns.Vendor.GetSellPrice(itemID)
  local sale, method = ns.Opportunities.BestSale(
    auctionPrice and auctionPrice * (1 - ns.Opportunities.AUCTION_HOUSE_CUT_RATE),
    sellPrice and sellPrice > 0 and sellPrice or nil
  )
  return sale, method == "auction" and typical or nil
end

-- What disenchanting one item is expected to bring at Typical prices, or Current ones: each material
-- it can yield, sold as SalePrice sells it, times its chance and average count. A material without a
-- price counts as nothing and makes the value uncertain. Nil when disenchanting isn't available, the
-- item doesn't disenchant, or none of its materials has a price.
---@param itemID number
---@param atCurrent boolean?
---@return ArbitrageDisenchantValue?
function ns.Disenchant.GetValue(itemID, atCurrent)
  if not ns.Disenchant.IsAvailable() then
    return nil
  end
  local results = GetResults(itemID)
  if results == nil then
    return nil
  end

  ---@type ArbitrageDisenchantValue
  local disenchant = { value = 0, reasons = {}, outcomes = {} }
  local isPriced = false
  for _, result in ipairs(results) do
    local price, typical = SalePrice(result.itemId, atCurrent)
    local value = price and price * result.probability / 100 * (result.minQuantity + result.maxQuantity) / 2
    if value then
      isPriced = true
      disenchant.value = disenchant.value + value
    end
    if result.probability >= MINOR_CHANCE then
      for _, reason in ipairs(value == nil and { MISSING_PRICE_REASON } or typical and typical.reasons or {}) do
        AddReason(disenchant.reasons, reason)
      end
    end
    disenchant.outcomes[#disenchant.outcomes + 1] = {
      itemID = result.itemId,
      chance = result.probability,
      minQuantity = result.minQuantity,
      maxQuantity = result.maxQuantity,
      value = value,
    }
  end
  disenchant.isUncertain = #disenchant.reasons > 0
  return isPriced and disenchant or nil
end

-- An outcome's chance, count, and material, such as "75% 2-3x Strange Dust", the chance first so a
-- narrow row cuts the name short rather than it.
---@param outcome ArbitrageDisenchantOutcome
---@return string
function ns.Disenchant.DescribeOutcome(outcome)
  local quantity = tostring(outcome.minQuantity)
  if outcome.maxQuantity ~= outcome.minQuantity then
    quantity = quantity .. "-" .. outcome.maxQuantity
  end
  local name = C_Item.GetItemInfo(outcome.itemID) or ("Item #" .. outcome.itemID)
  return ("%s%% %sx %s"):format(ns.ItemTable.FormatQuantity(outcome.chance), quantity, name)
end
