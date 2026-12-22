local _, ns = ...

ns.Vendor = {}

local frame = CreateFrame("Frame")

---@param itemID number
---@return number?
function ns.Vendor.GetSellPrice(itemID)
  local sellPrice = select(11, C_Item.GetItemInfo(itemID))
  return type(sellPrice) == "number" and sellPrice or nil
end

-- A merchant window fires this several times, and most visits sell at prices already kept, so views
-- refresh only when a price changed.
function ns.Vendor.CacheMerchantPrices()
  local updated = false
  for index = 1, GetMerchantNumItems() do
    local itemID = GetMerchantItemID(index)
    local info = C_MerchantFrame.GetItemInfo(index)
    local price = info.price
    local stackCount = info.stackCount
    ---@cast price number
    ---@cast stackCount number

    if price > 0 and stackCount > 0 and info.numAvailable == -1 and info.isPurchasable and not info.hasExtendedCost then
      updated = ns.Database.RecordVendorPrice(itemID, math.ceil(price / stackCount)) or updated
    end
  end

  if updated then
    ns.OpportunityPanel.Refresh()
    ns.HandInPanel.Refresh()
    ns.DatabaseIndex.InvalidateCrafts()
  end
end

function ns.Vendor.Register()
  frame:RegisterEvent("MERCHANT_SHOW")
  frame:RegisterEvent("MERCHANT_UPDATE")
  frame:SetScript("OnEvent", ns.Vendor.CacheMerchantPrices)
end
