local _, ns = ...

ns.Vendor = {}

local frame = CreateFrame("Frame")

---@param itemID number
---@return number?
function ns.Vendor.GetSellPrice(itemID)
  local sellPrice = select(11, C_Item.GetItemInfo(itemID))
  return type(sellPrice) == "number" and sellPrice or nil
end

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
      ns.Database.RecordVendorPrice(itemID, math.ceil(price / stackCount))
      updated = true
    end
  end

  if updated then
    ns.OpportunityPanel.Refresh()
    ns.HandInPanel.Refresh()
    ns.DatabaseIndex.Invalidate()
  end
end

function ns.Vendor.Register()
  frame:RegisterEvent("MERCHANT_SHOW")
  frame:RegisterEvent("MERCHANT_UPDATE")
  frame:SetScript("OnEvent", ns.Vendor.CacheMerchantPrices)
end
