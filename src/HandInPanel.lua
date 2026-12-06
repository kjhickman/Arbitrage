local _, ns = ...

ns.HandInPanel = {}

-- Keep the exact cost per Favor or reputation so the cheapest rows come first.
---@class ArbitrageHandInRow : ArbitrageItemTableItem
---@field prices ArbitrageHandInPrices
---@field reward number
---@field isDoneToday boolean
---@field fill string? what fills it, such as "10 Bronze Bar"
---@field fillName string? the material's name in lowercase, which the column sorts by
---@field container number?
---@field fillPerReward number?
---@field buyAndFillPerReward number?

---@class ArbitrageHandInTerms
---@field reward ArbitrageTerm
---@field fill ArbitrageTerm
---@field container ArbitrageTerm
---@field fillPerReward ArbitrageTerm
---@field buyAndFillPerReward ArbitrageTerm

---@class ArbitrageHandInView
---@field heading string
---@field hint string
---@field namePrefix string
---@field minItemWidth number
---@field profileName string
---@field layoutKey ArbitrageColumnLayoutKey
---@field terms ArbitrageHandInTerms
---@field RewardLine fun(prices: ArbitrageHandInPrices): string

---@class ArbitrageHandInPanelEntry
---@field kind ArbitrageHandInKind
---@field view ArbitrageHandInView
---@field panel Frame
---@field table ArbitrageItemTable
---@field pricesByItemID table<number, ArbitrageHandInPrices>? prices from the last render

local FormatMoney = ns.ItemTable.FormatMoney
local FormatQuantity = ns.ItemTable.FormatQuantity
local Terminology = ns.Terminology

-- Writs handed in today stay readable for anyone shopping ahead for tomorrow.
local DONE_WRIT_ALPHA = 0.4

-- What each tab says. Every crate's or writ's name starts with its prefix, which the table leaves
-- out to make room.
---@type table<ArbitrageHandInKind, ArbitrageHandInView>
local VIEWS = {
  crate = {
    heading = Terminology.waylaidCrates.label,
    hint = Terminology.waylaidCrates.definition,
    namePrefix = "Waylaid Crate: ",
    -- Room for Flowering Artisan Herbs, the longest crate name without its prefix.
    minItemWidth = 130,
    profileName = "Crates",
    layoutKey = "crateColumns",
    terms = {
      reward = Terminology.crateFavor,
      fill = Terminology.crateBundle,
      container = Terminology.cratePrice,
      fillPerReward = Terminology.currentFillPerFavor,
      buyAndFillPerReward = Terminology.currentBuyAndFillPerFavor,
    },
    RewardLine = function(prices)
      return ("Hand it in for %d Merchant's Favor and %s."):format(
        prices.reward,
        C_CurrencyInfo.GetCoinTextureString(prices.coin, 12)
      )
    end,
  },
  writ = {
    heading = Terminology.craftsmansWrits.label,
    hint = Terminology.craftsmansWrits.definition,
    namePrefix = "Craftsman's Writ: ",
    -- Room for Limited Invulnerability Potion, the longest writ name without its prefix.
    minItemWidth = 170,
    profileName = "Writs",
    layoutKey = "writColumns",
    terms = {
      reward = Terminology.writReputation,
      fill = Terminology.writRequest,
      container = Terminology.writPrice,
      fillPerReward = Terminology.currentFillPerReputation,
      buyAndFillPerReward = Terminology.currentBuyAndFillPerReputation,
    },
    RewardLine = function(prices)
      return ("Hand it in for %d reputation and a Coin Pouch worth %s on average. Each writ counts once a day."):format(
        prices.reward,
        C_CurrencyInfo.GetCoinTextureString(prices.coin, 12)
      )
    end,
  },
}

---@type table<ArbitrageHandInKind, ArbitrageHandInPanelEntry>
local entries = {}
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

-- Coin amounts show whole copper, even when a price is fractional.
---@param value number
---@return number
local function Round(value)
  return math.floor(value + 0.5)
end

-- Round for display only, so equal-looking costs still sort cheapest first.
---@param value number?
---@return string?
local function PerReward(value)
  if value == nil then
    return nil
  end
  value = Round(value)
  if value < 0 then
    return "-" .. FormatMoney(-value)
  end
  return FormatMoney(value)
end

-- Costs sort cheapest first, so the best crates and writs lead.
---@param terms ArbitrageHandInTerms
---@return ArbitrageItemTableColumn[]
local function Columns(terms)
  return {
    {
      key = "reward",
      label = terms.reward.label,
      width = 48,
      explanation = terms.reward.definition,
      format = function(row)
        return tostring(row.reward)
      end,
    },
    {
      key = "fill",
      field = "fillName",
      label = terms.fill.label,
      width = 140,
      explanation = terms.fill.definition,
      ascending = true,
      format = function(row)
        return row.fill
      end,
    },
    {
      key = "container",
      label = terms.container.label,
      width = 80,
      explanation = terms.container.definition,
      ascending = true,
      format = function(row)
        return row.container and FormatMoney(row.container)
      end,
    },
    {
      key = "fillPerReward",
      label = terms.fillPerReward.label,
      width = 88,
      explanation = terms.fillPerReward.definition,
      ascending = true,
      format = function(row)
        return PerReward(row.fillPerReward)
      end,
    },
    {
      key = "buyAndFillPerReward",
      label = terms.buyAndFillPerReward.label,
      width = 120,
      explanation = terms.buyAndFillPerReward.definition,
      ascending = true,
      format = function(row)
        return PerReward(row.buyAndFillPerReward)
      end,
    },
  }
end

-- What the table and the shopping list fill with: the cheapest at Current prices, or at Typical
-- prices when nothing that fills it is listed.
---@param prices ArbitrageHandInPrices
---@return ArbitrageHandInPrice
local function FillPrice(prices)
  return prices.current.fill and prices.current or prices.typical
end

-- A material name or a writ turn-in can change what a row shows without changing its price.
---@param kind ArbitrageHandInKind
---@param pricesByItemID table<number, ArbitrageHandInPrices>
---@return ArbitrageHandInRow[]
local function BuildRows(kind, pricesByItemID)
  local rows = {}
  for _, itemID in ipairs(ns.HandIns.GetItemIDs(kind)) do
    local prices = pricesByItemID[itemID]
    local current = prices.current
    local material = FillPrice(prices).material
    local name = material and ItemName(material.itemID)
    rows[#rows + 1] = {
      itemID = itemID,
      prices = prices,
      reward = prices.reward,
      isDoneToday = prices.questID ~= nil and C_QuestLog.IsQuestFlaggedCompleted(prices.questID),
      fill = material and FormatQuantity(material.quantity) .. " " .. name,
      fillName = name and strlower(name),
      container = current.container,
      fillPerReward = current.fillPerReward,
      buyAndFillPerReward = current.buyAndFillPerReward,
    }
  end
  return rows
end

-- Recheck prices when the tab opens or prices change.
---@param entry ArbitrageHandInPanelEntry
local function Render(entry)
  local job = entry.view.profileName
  ns.Profile.Start(job, "Pricing")
  local pricesByItemID = {}
  for _, itemID in ipairs(ns.HandIns.GetItemIDs(entry.kind)) do
    pricesByItemID[itemID] = assert(ns.HandIns.Price(itemID))
  end
  local rows = BuildRows(entry.kind, pricesByItemID)
  ns.Profile.Size(job, #rows, entry.kind .. "s")
  ns.Profile.Finish(job)
  entry.pricesByItemID = pricesByItemID
  entry.table.SetItems(rows, true)
end

-- Prices every crate or writ again on whichever tab can be seen; a hidden tab prices them as it
-- shows.
function ns.HandInPanel.Refresh()
  for _, entry in pairs(entries) do
    if entry.panel:IsVisible() then
      Render(entry)
    end
  end
end

-- A row that used to show a writ handed in today may now show one that still counts.
---@param prefix string
---@param row ArbitrageItemTableRow
---@param item ArbitrageHandInRow
---@param itemName string
local function PopulateRow(prefix, row, item, itemName)
  if itemName:sub(1, #prefix) == prefix then
    itemName = itemName:sub(#prefix + 1)
  end
  row.itemName:SetText(itemName)
  row:SetAlpha(item.isDoneToday and DONE_WRIT_ALPHA or 1)
end

-- What handing it in pays, then what filling it takes, bought or made.
---@param view ArbitrageHandInView
---@param row ArbitrageHandInRow
local function AddTooltipLines(view, row)
  local prices = row.prices
  local Coins = C_CurrencyInfo.GetCoinTextureString
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(view.RewardLine(prices), 1, 1, 1, true)
  if row.isDoneToday then
    GameTooltip:AddLine("You handed this in today. It counts again after the daily reset.", nil, nil, nil, true)
  end

  local price = FillPrice(prices)
  local plan, material = price.fill, price.material
  if plan and material and row.fill then
    local basis = price == prices.current and Terminology.current.label or Terminology.typical.label
    local made = plan.leaves[material.itemID] == nil and ", made from these" or ""
    GameTooltip:AddLine(("Fill with %s%s at %s prices:"):format(row.fill, made, basis), nil, nil, nil, true)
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

-- Adds filling it the cheapest way to the shopping list, which then lists the empty crate or the
-- writ and what fills it. Nothing to add while nothing that fills it has a price.
---@param row ArbitrageHandInRow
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

-- The player might leave the tab before the redraw.
local function RedrawRows()
  redrawPending = false
  for _, entry in pairs(entries) do
    if entry.panel:IsVisible() and entry.pricesByItemID then
      entry.table.SetItems(BuildRows(entry.kind, entry.pricesByItemID), true)
    end
  end
end

-- Several material names can arrive in one frame. Redraw once for the batch.
local function QueueRedraw()
  if not redrawPending then
    redrawPending = true
    C_Timer.After(0, RedrawRows)
  end
end

-- A loaded material name can change how Fill With sorts.
---@param entry ArbitrageHandInPanelEntry
---@param itemID number
---@param success boolean
local function OnItemInfo(entry, itemID, success)
  entry.table.HandleItemInfoReceived(itemID, success)
  if not (success and requestedNames[itemID]) then
    return
  end
  requestedNames[itemID] = nil
  QueueRedraw()
end

local handlers = {
  GET_ITEM_INFO_RECEIVED = OnItemInfo,
  ITEM_DATA_LOAD_RESULT = OnItemInfo,
  QUEST_TURNED_IN = QueueRedraw,
}

---@param panel Frame
---@param controlsParent Frame
---@param kind ArbitrageHandInKind
function ns.HandInPanel.Create(panel, controlsParent, kind)
  local view = assert(VIEWS[kind])
  -- Centered on the control row, clear of the portrait.
  local heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  heading:SetPoint("LEFT", controlsParent, "TOPLEFT", 66, -49)
  heading:SetText(view.heading)

  -- Spans the table, from the item column to the scroll bar.
  local hint = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  hint:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -6)
  hint:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -27, -6)
  hint:SetJustifyH("LEFT")
  hint:SetWordWrap(false)
  hint:SetText(view.hint)

  local itemTable = ns.ItemTable.Create(panel, {
    itemLabel = "Item",
    minItemWidth = view.minItemWidth,
    columns = Columns(view.terms),
    layoutKey = view.layoutKey,
    defaultSortKey = "buyAndFillPerReward",
    populateRow = function(row, item, itemName)
      PopulateRow(view.namePrefix, row, item, itemName)
    end,
    addTooltipLines = function(row)
      AddTooltipLines(view, row)
    end,
    contextMenu = ContextMenu,
    profileName = view.profileName .. " Table",
  })
  itemTable.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", 16, -24)

  local entry = { kind = kind, view = view, panel = panel, table = itemTable }
  entries[kind] = entry

  -- Material names and today's turn-ins only matter while the tab shows.
  local events = CreateFrame("Frame")
  events:SetScript("OnEvent", function(_, event, ...)
    handlers[event](entry, ...)
  end)
  panel:SetScript("OnShow", function()
    for event in pairs(handlers) do
      events:RegisterEvent(event)
    end
    Render(entry)
  end)
  panel:SetScript("OnHide", function()
    for event in pairs(handlers) do
      events:UnregisterEvent(event)
    end
  end)
end
