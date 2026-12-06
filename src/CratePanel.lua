local _, ns = ...

ns.CratePanel = {}

-- A Waylaid Crate as the table shows it, with its costs in whole copper for each Merchant's Favor.
---@class ArbitrageCrateRow : ArbitrageItemTableItem
---@field prices ArbitrageWaylaidCratePrices
---@field favor number
---@field bundle string? the cheapest bundle, such as "10 Bronze Bar"
---@field bundleName string? its material's name in lowercase, which the column sorts by
---@field crate number?
---@field fillPerFavor number?
---@field buyAndFillPerFavor number?

---@class ArbitrageCratePanelEntry
---@field panel Frame
---@field table ArbitrageItemTable

local FormatMoney = ns.ItemTable.FormatMoney
local FormatQuantity = ns.ItemTable.FormatQuantity
local Terminology = ns.Terminology
-- Every crate's name starts with this, which the table leaves out to make room.
local NAME_PREFIX = "Waylaid Crate: "
-- The Item column keeps room for the longest name without its prefix, Flowering Artisan Herbs.
local MIN_ITEM_WIDTH = 130
local HINT = "Costs are for each Merchant's Favor, less the coin handing a crate in pays. "
  .. "Right-click a crate to add it to your shopping list."

---@type ArbitrageCratePanelEntry?
local entry
-- Materials named in the table whose names were asked for and haven't loaded. One that fails to
-- load stays here, so it isn't asked for again.
---@type table<number, true>
local requestedNames = {}
local redrawPending = false

---@param itemID number
---@return string
local function ItemName(itemID)
  local name = C_Item.IsItemDataCachedByID(itemID) and C_Item.GetItemInfo(itemID)
  if name then
    return name
  end
  if not requestedNames[itemID] then
    requestedNames[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
  return "Item #" .. itemID
end

-- A cost for each Favor, below zero when the coin pays for the whole bundle.
---@param value number?
---@return string?
local function PerFavor(value)
  if value == nil then
    return nil
  end
  if value < 0 then
    return "-" .. FormatMoney(-value)
  end
  return FormatMoney(value)
end

---@param value number?
---@return number?
local function Round(value)
  return value and math.floor(value + 0.5)
end

-- Costs sort cheapest first, so the best crates lead.
---@type ArbitrageItemTableColumn[]
local COLUMNS = {
  {
    key = "favor",
    label = Terminology.crateFavor.label,
    width = 48,
    explanation = Terminology.crateFavor.definition,
    format = function(row)
      return tostring(row.favor)
    end,
  },
  {
    key = "bundle",
    field = "bundleName",
    label = Terminology.crateBundle.label,
    width = 140,
    explanation = Terminology.crateBundle.definition,
    ascending = true,
    format = function(row)
      return row.bundle
    end,
  },
  {
    key = "crate",
    label = Terminology.cratePrice.label,
    width = 80,
    explanation = Terminology.cratePrice.definition,
    ascending = true,
    format = function(row)
      return row.crate and FormatMoney(row.crate)
    end,
  },
  {
    key = "fillPerFavor",
    label = Terminology.currentFillPerFavor.label,
    width = 88,
    explanation = Terminology.currentFillPerFavor.definition,
    ascending = true,
    format = function(row)
      return PerFavor(row.fillPerFavor)
    end,
  },
  {
    key = "buyAndFillPerFavor",
    label = Terminology.currentBuyAndFillPerFavor.label,
    width = 120,
    explanation = Terminology.currentBuyAndFillPerFavor.definition,
    ascending = true,
    format = function(row)
      return PerFavor(row.buyAndFillPerFavor)
    end,
  },
}

-- The bundle the table and the shopping list fill a crate with: the cheapest at Current prices, or
-- at Typical prices when none of its bundles is listed.
---@param prices ArbitrageWaylaidCratePrices
---@return ArbitrageWaylaidCratePrice
local function FillPrice(prices)
  return prices.current.fill and prices.current or prices.typical
end

---@return ArbitrageCrateRow[]
local function BuildRows()
  local rows = {}
  for _, itemID in ipairs(ns.WaylaidCrates.GetItemIDs()) do
    local prices = assert(ns.WaylaidCrates.Price(itemID))
    local current = prices.current
    local bundle = FillPrice(prices).bundle
    local name = bundle and ItemName(bundle.itemID)
    rows[#rows + 1] = {
      itemID = itemID,
      prices = prices,
      favor = prices.favor,
      bundle = bundle and FormatQuantity(bundle.quantity) .. " " .. name,
      bundleName = name and strlower(name),
      crate = current.crate,
      fillPerFavor = Round(current.fillPerFavor),
      buyAndFillPerFavor = Round(current.buyAndFillPerFavor),
    }
  end
  return rows
end

local function Render()
  ns.Profile.Start("Crates", "Pricing")
  local rows = BuildRows()
  ns.Profile.Size("Crates", #rows, "crates")
  ns.Profile.Finish("Crates")
  entry.table.SetItems(rows, true)
end

-- Prices every crate again while the tab can be seen; a hidden tab prices them as it shows.
function ns.CratePanel.Refresh()
  if entry and entry.panel:IsVisible() then
    Render()
  end
end

---@param row ArbitrageItemTableRow
---@param _ ArbitrageCrateRow
---@param itemName string
local function PopulateRow(row, _, itemName)
  if itemName:sub(1, #NAME_PREFIX) == NAME_PREFIX then
    itemName = itemName:sub(#NAME_PREFIX + 1)
  end
  row.itemName:SetText(itemName)
end

-- What handing the crate in pays, then what filling it takes, bought or made.
---@param row ArbitrageCrateRow
local function AddTooltipLines(row)
  local prices = row.prices
  local Coins = C_CurrencyInfo.GetCoinTextureString
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(
    ("Hand it in for %d Merchant's Favor and %s."):format(prices.favor, Coins(prices.coin, 12)),
    1,
    1,
    1,
    true
  )

  local price = FillPrice(prices)
  local plan, bundle = price.fill, price.bundle
  if plan and bundle and row.bundle then
    local basis = price == prices.current and Terminology.current.label or Terminology.typical.label
    local made = plan.leaves[bundle.itemID] == nil and ", made from these" or ""
    GameTooltip:AddLine(("Fill with %s%s at %s prices:"):format(row.bundle, made, basis), nil, nil, nil, true)
    local lines = {}
    for itemID, leaf in pairs(plan.leaves) do
      local label = FormatQuantity(leaf.quantity) .. " " .. ItemName(itemID)
      if leaf.source == "vendor" then
        label = label .. " (vendor)"
      end
      lines[#lines + 1] = { label = label, cost = Round(leaf.price * leaf.quantity) }
    end
    table.sort(lines, function(left, right)
      return left.label < right.label
    end)
    for _, line in ipairs(lines) do
      GameTooltip:AddDoubleLine(line.label, Coins(line.cost, 12), 1, 1, 1, 1, 1, 1)
    end
  end

  if prices.typical.isUncertain then
    GameTooltip:AddLine("Typical estimate: " .. table.concat(prices.typical.reasons, ", "), 1, 0.82, 0, true)
  end
end

-- Adds filling the crate with its cheapest bundle to the shopping list, which then lists the empty
-- crate and the bundle's material. Nothing to add while no bundle has a price.
---@param row ArbitrageCrateRow
---@param rootDescription table
local function ContextMenu(row, rootDescription)
  local plan = FillPrice(row.prices).fill
  local recipeKey = plan and plan.recipeKey
  local atBuyout = row.prices.current.fill ~= nil
  rootDescription
    :CreateButton("Add to Shopping List", function()
      if recipeKey then
        ns.ShoppingList.AddCraft(row.itemID, recipeKey, 1, atBuyout)
      end
    end)
    :SetEnabled(recipeKey ~= nil)
end

-- A crate's name loads for the table, and a material's for its bundle, which draws the rows again
-- once a frame.
---@param itemID number
---@param success boolean
local function OnItemInfo(itemID, success)
  entry.table.HandleItemInfoReceived(itemID, success)
  if not (success and requestedNames[itemID]) then
    return
  end
  requestedNames[itemID] = nil
  if not redrawPending then
    redrawPending = true
    C_Timer.After(0, function()
      redrawPending = false
      ns.CratePanel.Refresh()
    end)
  end
end

local handlers = {
  GET_ITEM_INFO_RECEIVED = OnItemInfo,
  ITEM_DATA_LOAD_RESULT = OnItemInfo,
}

---@param panel Frame
---@param controlsParent Frame
function ns.CratePanel.Create(panel, controlsParent)
  -- Centered on the control row, clear of the portrait.
  local heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  heading:SetPoint("LEFT", controlsParent, "TOPLEFT", 66, -49)
  heading:SetText("Waylaid Crates")

  -- Spans the table, from the item column to the scroll bar.
  local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -6)
  hint:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -27, -6)
  hint:SetJustifyH("LEFT")
  hint:SetWordWrap(false)
  hint:SetText(HINT)

  local itemTable = ns.ItemTable.Create(panel, {
    itemLabel = "Item",
    minItemWidth = MIN_ITEM_WIDTH,
    columns = COLUMNS,
    layoutKey = "crateColumns",
    defaultSortKey = "buyAndFillPerFavor",
    populateRow = PopulateRow,
    addTooltipLines = AddTooltipLines,
    contextMenu = ContextMenu,
    profileName = "Crates Table",
  })
  itemTable.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -24)

  -- Item names only matter while the tab shows, and it draws every row as it shows.
  local events = CreateFrame("Frame")
  events:SetScript("OnEvent", function(_, event, ...)
    handlers[event](...)
  end)
  panel:SetScript("OnShow", function()
    for event in pairs(handlers) do
      events:RegisterEvent(event)
    end
    Render()
  end)
  panel:SetScript("OnHide", function()
    for event in pairs(handlers) do
      events:UnregisterEvent(event)
    end
  end)

  entry = { panel = panel, table = itemTable }
end
