local NewEnvironment = dofile("tests/support/Environment.lua")

describe("DatabasePanel", function()
  local DAY = 24 * 60 * 60
  local NOW = 100 * DAY
  local environment
  local harness
  local content
  local components

  local function AddItem(dbKey, item)
    harness.databaseItems[dbKey] = { days = {}, latest = item.lastSeen }
    harness.marketValues[dbKey] = item.market
    harness.latestBuyouts[dbKey] = item.latestBuyout
  end

  local function OpenDatabaseTab()
    harness.ns.Window.Toggle()
    environment.ArbitrageWindow.Tabs[2]:Click()
    content = harness.GetWindowContents()[2]
    components = harness.FindComponents(content)
  end

  local function VisibleKeys()
    local keys = {}
    for _, row in ipairs(components.scrollBox.frames) do
      if row:IsShown() then
        keys[#keys + 1] = row.item.dbKey
      end
    end
    return keys
  end

  local function FindRow(dbKey)
    for _, row in ipairs(components.scrollBox.frames) do
      if row:IsShown() and row.item.dbKey == dbKey then
        return row
      end
    end
    error("no visible row for " .. dbKey)
  end

  local function EmptyMessage()
    for _, fontString in ipairs(harness.createdFontStrings) do
      if fontString.parent == components.tableBackground and fontString.template == "GameFontHighlight" then
        return fontString:IsShown() and fontString.text or nil
      end
    end
  end

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    local NewHarness = assert(loadfile("tests/support/AuctionHouseHarness.lua"), "loads AuctionHouseHarness.lua")()
    harness = NewHarness()
    harness.SetCurrentTime(NOW)
    harness.databaseStatus.latestScan = NOW - 60 * 60

    harness.itemInfo[100] = { "Flask", "item:100", 1, 1, 1, "", "", 20, "", 1000, 250 }
    harness.itemInfo[200] = { "Iron Bar", "item:200", 1, 1, 1, "", "", 20, "", 2000, 0 }
    harness.itemInfo[300] = { "Sword", "item:300", 2, 1, 1, "", "", 1, "", 3000, 500 }
    harness.itemInfo["item:300::::::::1:1485:::1:12722"] =
      { "Sword of the Bear", "item:300::::::::1:1485:::1:12722", 2, 1, 1, "", "", 1, "", 3000, 500 }
    harness.itemClasses[100] = 0
    harness.itemClasses[200] = 7
    harness.itemClasses[300] = 2
    harness.itemClasses[400] = 7

    AddItem("100", {
      lastSeen = NOW - 60 * 60,
      market = { value = 5000, scanCount = 6, isUncertain = false, reasons = {} },
      latestBuyout = 4500,
    })
    AddItem("200", {
      lastSeen = NOW - 2 * DAY,
      market = { value = 120, scanCount = 2, isUncertain = true, reasons = { "limited scans" } },
    })
    AddItem("equip:300:12722", { lastSeen = NOW - 20 * DAY })
    -- The client has not loaded this item's name yet.
    AddItem("400", {
      lastSeen = NOW - 60 * 60,
      market = { value = 900, scanCount = 4, isUncertain = false, reasons = {} },
    })
    harness.craftingCosts[100] = { cost = 4321.4, isUncertain = false, reasons = {}, leaves = {} }
    harness.craftingCosts[200] = { isUnknown = true }
    harness.craftingCosts[400] = { cost = 7510.6, isUncertain = true, reasons = { "limited days" }, leaves = {} }
  end)

  -- Each row read asks once when its item was last seen.
  local function CountRowsRead()
    local GetLastSeen, count = harness.ns.Database.GetLastSeen, 0
    harness.ns.Database.GetLastSeen = function(...)
      count = count + 1
      return GetLastSeen(...)
    end
    return function()
      return count
    end
  end

  it("puts the tab's name in the control row and starts the table at the top of the panel", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    local heading
    for _, fontString in ipairs(harness.createdFontStrings) do
      if fontString.parent == content and fontString.template == "GameFontNormalLarge" then
        heading = fontString
      end
    end
    assert.are.equal("Database", assert(heading, "titles the panel").text)
    assert.are.equal(environment.ArbitrageWindow.Tabs[2].text, heading.text)
    -- The control row is 22 pixels tall from 38 below the window's top, so its middle is at 49.
    assert.are.same({ "LEFT", environment.ArbitrageWindow, "TOPLEFT", 66, -49 }, heading.points[1])
    assert.are.same({ "TOPLEFT", content, "TOPLEFT", 16, -4 }, components.tableBackground.points[1])
  end)

  it("reads the database in the background and lists every stored item, priciest first", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    assert.are.equal("Reading the price database...", EmptyMessage())
    assert.are.same({}, VisibleKeys())

    harness.RunAllTimers()
    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys())
    assert.is_nil(EmptyMessage())
    assert.is_true(components.headers["Typical"].Arrow.shown)
  end)

  it("reads the database as long each frame as Scan Work Per Frame allows", function()
    setfenv(1, environment)
    for itemID = 501, 520 do
      AddItem(tostring(itemID), { lastSeen = NOW })
    end
    harness.SetProfileStep(1)
    -- A read after the first keeps showing the old rows, so this waits for new ones.
    local function FramesToRead()
      local previous = harness.ns.DatabaseIndex.Get().rows
      local frames = 0
      repeat
        harness.RunTimers()
        frames = frames + 1
        assert(frames < 100, "the read finishes")
      until harness.ns.DatabaseIndex.Get().rows ~= previous
      return frames
    end

    ARBITRAGE_CONFIG.scanWorkBudget = 4
    OpenDatabaseTab()
    local slowFrames = FramesToRead()
    ARBITRAGE_CONFIG.scanWorkBudget = 20
    harness.ns.DatabaseIndex.Invalidate()
    local fastFrames = FramesToRead()
    assert.is_true(fastFrames < slowFrames, fastFrames .. " frames at 20 ms, " .. slowFrames .. " at 4 ms")
  end)

  it("gathers the refreshes for items that load in the background", function()
    setfenv(1, environment)
    AddItem("401", { lastSeen = NOW })
    AddItem("402", { lastSeen = NOW })
    OpenDatabaseTab()
    harness.RunAllTimers()
    local Refresh, refreshes = harness.ns.DatabasePanel.Refresh, 0
    harness.ns.DatabasePanel.Refresh = function(...)
      refreshes = refreshes + 1
      return Refresh(...)
    end

    for _, itemID in ipairs({ 401, 402 }) do
      harness.itemInfo[itemID] = { "Junk", "item:" .. itemID, 0 }
      harness.FireEvent("ITEM_DATA_LOAD_RESULT", itemID, true)
      harness.RunTimers()
    end
    assert.are.equal(0, refreshes)
    harness.RunAllTimers()
    assert.are.equal(1, refreshes)
    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys())
  end)

  it("leaves the rows alone when a refresh changes nothing shown", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()
    local SetDataProvider, redraws = components.scrollBox.SetDataProvider, 0
    components.scrollBox.SetDataProvider = function(...)
      redraws = redraws + 1
      return SetDataProvider(...)
    end

    harness.ns.DatabasePanel.Refresh(true)
    assert.are.equal(0, redraws)
    components.searchBox:Type("flask")
    assert.are.equal(1, redraws)
    assert.are.same({ "100" }, VisibleKeys())
  end)

  it("refreshes when gear stats finish only for a Stats filter", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    repeat
      harness.RunTimers()
    until harness.ns.DatabaseIndex.Get().rows
    local Refresh, refreshes = harness.ns.DatabasePanel.Refresh, 0
    harness.ns.DatabasePanel.Refresh = function(...)
      refreshes = refreshes + 1
      return Refresh(...)
    end

    harness.RunAllTimers()
    assert.are.equal(0, refreshes)
  end)

  it("keeps an item's name and icon on a redraw while the client briefly has no data for it", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()
    harness.itemInfo[100] = nil

    components.searchBox:Type("fla")
    local flask = FindRow("100")
    assert.are.equal("Flask", flask.itemName.text)
    assert.are.equal(1000, flask.icon.texture)
  end)

  it("refreshes for an item that loads as grey once a row shows it", function()
    setfenv(1, environment)
    -- More items than rows on screen, all priced above the grey one, which sorts to the bottom.
    for itemID = 501, 520 do
      AddItem(tostring(itemID), {
        lastSeen = NOW,
        market = { value = itemID * 100, scanCount = 5, isUncertain = false, reasons = {} },
      })
    end
    AddItem("401", { lastSeen = NOW })
    OpenDatabaseTab()
    harness.RunAllTimers()
    local Refresh, refreshes = harness.ns.DatabasePanel.Refresh, 0
    harness.ns.DatabasePanel.Refresh = function(...)
      refreshes = refreshes + 1
      return Refresh(...)
    end

    harness.itemInfo[401] = { "Junk", "item:401", 0 }
    harness.FireEvent("ITEM_DATA_LOAD_RESULT", 401, true)
    harness.RunAllTimers()
    assert.are.equal(0, refreshes)

    local function ShowsGreyItem()
      for _, dbKey in ipairs(VisibleKeys()) do
        if dbKey == "401" then
          return true
        end
      end
      return false
    end
    components.scrollBox:SetScrollOffset(9)
    assert.is_true(ShowsGreyItem())
    harness.RunAllTimers()
    assert.are.equal(1, refreshes)
    assert.is_false(ShowsGreyItem())
  end)

  it("hides grey items, including ones that load after the read, without sorting again", function()
    setfenv(1, environment)
    harness.itemInfo[100][3] = 0
    local sort, sorts = table.sort, 0
    environment.table = setmetatable({
      sort = function(...)
        sorts = sorts + 1
        return sort(...)
      end,
    }, { __index = table })
    OpenDatabaseTab()
    harness.RunAllTimers()
    assert.are.same({ "400", "200", "equip:300:12722" }, VisibleKeys())
    local sortsWhenShown = sorts

    harness.itemInfo[400] = { "Junk", "item:400", 0 }
    harness.FireEvent("ITEM_DATA_LOAD_RESULT", 400, true)
    harness.RunAllTimers()
    assert.are.same({ "200", "equip:300:12722" }, VisibleKeys())
    assert.are.equal(sortsWhenShown, sorts, "leaves the grey item out without sorting again")
  end)

  it("drops a grey item that loads mid-read without starting the read over", function()
    setfenv(1, environment)
    local reads = 0
    local GetItemKeys = harness.ns.Database.GetItemKeys
    harness.ns.Database.GetItemKeys = function()
      reads = reads + 1
      return GetItemKeys()
    end
    harness.SetProfileStep(10)
    OpenDatabaseTab()
    -- One row a frame: 100, 200, then 400, which waits on item data.
    harness.RunTimers()
    harness.RunTimers()
    harness.RunTimers()
    assert.are.equal("Reading the price database...", EmptyMessage())

    harness.itemInfo[400] = { "Junk", "item:400", 0 }
    harness.FireEvent("ITEM_DATA_LOAD_RESULT", 400, true)
    harness.RunAllTimers()
    assert.are.equal(1, reads)
    assert.are.same({ "100", "200", "equip:300:12722" }, VisibleKeys())
  end)

  it("shows every price column with explicit missing values and yellow uncertain prices", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    local explanations = {
      ["Typical"] = "The item's usual price over the last 14 days.",
      ["Current"] = "The item's cheapest listing price in the latest scan.",
      ["Typical Craft Cost"] = "Cheapest way to make one item at Typical prices, including vendors and intermediate crafts. Materials made on a cooldown, such as Mooncloth, count at the price to buy them.",
      ["Last Seen"] = "When a scan last listed this item. Scans older than 30 days are discarded.",
    }
    assert(components.headers.Item, "creates the item header")
    for label, explanation in pairs(explanations) do
      local header = assert(components.headers[label], "creates the " .. label .. " header")
      header.scripts.OnEnter(header)
      assert.are.equal(explanation, harness.tooltipLines[#harness.tooltipLines])
      header.scripts.OnLeave(header)
    end

    local flask = FindRow("100")
    assert.are.equal("Flask", flask.itemName.text)
    assert.are.equal("50s 00c", harness.PlainMoney(flask.marketValue.text))
    assert.are.equal(1, flask.marketValue.textColor[2])
    assert.are.equal("45s 00c", harness.PlainMoney(flask.latestBuyout.text))
    assert.are.equal("43s 21c", harness.PlainMoney(flask.craftCost.text))
    assert.are.equal(1, flask.craftCost.textColor[2])
    assert.are.equal("1 hour ago", flask.lastSeen.text)

    local ironBar = FindRow("200")
    assert.are.equal("1s 20c", harness.PlainMoney(ironBar.marketValue.text))
    assert.are.equal(0.82, ironBar.marketValue.textColor[2])
    assert.are.equal("—", ironBar.latestBuyout.text)
    assert.are.equal("?", ironBar.craftCost.text)

    local sword = FindRow("equip:300:12722")
    assert.are.equal("Sword of the Bear", sword.itemName.text)
    assert.are.same({ 0.12, 1, 0 }, sword.itemName.textColor)
    assert.are.equal("—", sword.marketValue.text)
    assert.are.equal("—", sword.craftCost.text)
    assert.are.equal("20 days ago", sword.lastSeen.text)

    local herb = FindRow("400")
    assert.are.equal("Item #400", herb.itemName.text)
    assert.are.same({ 1, 1, 1 }, herb.itemName.textColor)

    -- A reused row drops the previous item's rarity color.
    components.searchBox:Type("bear")
    local row = components.scrollBox.frames[1]
    assert.are.same({ 0.12, 1, 0 }, row.itemName.textColor)
    components.searchBox:Type("400")
    assert.are.equal(row, components.scrollBox.frames[1])
    assert.are.same({ 1, 1, 1 }, row.itemName.textColor)
    assert.are.equal("75s 11c", harness.PlainMoney(herb.craftCost.text))
    assert.are.equal(0.82, herb.craftCost.textColor[2])
  end)

  it("shows units listed, and each item's region-wide sale rate when the Companion brought one", function()
    setfenv(1, environment)
    harness.listed["100"] = 12795
    harness.listed["200"] = 4
    harness.sales[100] = { 2400, 0.887 }
    harness.sales[200] = { 110, 0.004 }
    -- The sword's base item ID has no sales; its variant's key isn't an item ID.
    OpenDatabaseTab()
    harness.RunAllTimers()

    local header = components.headers["Sale Rate"]
    header.scripts.OnEnter(header)
    assert.are.equal(
      "Share of this item's auctions that sell across your region, from TradeSkillMaster through Arbitrage Companion. Blank for random-enchant gear, whose figures blend every enchant.",
      harness.tooltipLines[#harness.tooltipLines]
    )
    header.scripts.OnLeave(header)

    local flask, ironBar, sword = FindRow("100"), FindRow("200"), FindRow("equip:300:12722")
    assert.are.same({ "12,795", "89%" }, { flask.listed.text, flask.saleRate.text })
    assert.are.same({ "4", "<1%" }, { ironBar.listed.text, ironBar.saleRate.text })
    assert.are.same({ "—", "—" }, { sword.listed.text, sword.saleRate.text })

    -- Rows without a value follow by item ID.
    components.headers["Sale Rate"]:Click()
    assert.are.same({ "100", "200", "equip:300:12722", "400" }, VisibleKeys())
    components.headers.Listed:Click()
    assert.are.same({ "100", "200", "equip:300:12722", "400" }, VisibleKeys())
  end)

  it("customizes its columns and sort apart from Opportunities, and offers Sale Rate with the Companion", function()
    setfenv(1, environment)
    harness.sales[100] = { 2400, 0.887 }
    OpenDatabaseTab()
    harness.RunAllTimers()

    components.headers.Listed:Click("RightButton")
    local menu = harness.contextMenus[#harness.contextMenus]
    local labels = {}
    for _, entry in ipairs(menu.entries) do
      if entry.IsSelected then
        labels[#labels + 1] = entry.label
      end
    end
    assert.are.same({ "Typical", "Current", "Typical Craft Cost", "Listed", "Sale Rate", "Last Seen" }, labels)

    menu:Find("Listed").Pick()
    assert.is_false(components.headers.Listed:IsShown())
    assert.is_false(FindRow("100").listed:IsShown())
    components.headers["Typical Craft Cost"]:Click()
    assert.are.same(
      { shown = { listed = false }, sortKey = "craftCost", sortAscending = false },
      ARBITRAGE_CONFIG.databaseColumns
    )
    assert.are.same({}, ARBITRAGE_CONFIG.opportunityColumns)

    -- The Item column keeps 130 pixels.
    harness.DragResizeHandle(components.headers["Typical"].ResizeHandle, -500)
    assert.are.equal(130, components.headers.Item.width)
    assert.are.equal(106, FindRow("100").itemName.width)
  end)

  it("sorts craftable items by crafting cost ahead of items nothing known can make", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    components.headers["Typical Craft Cost"]:Click()
    assert.are.same({ "400", "100", "200", "equip:300:12722" }, VisibleKeys())
    components.headers["Typical Craft Cost"]:Click()
    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys())
  end)

  it("lists random-suffix variants instead of the base item that blends them all", function()
    setfenv(1, environment)
    -- Every scan of a variant also prices the base item ID.
    AddItem("300", { lastSeen = NOW - 20 * DAY, market = { value = 999999, scanCount = 9, isUncertain = false } })
    OpenDatabaseTab()
    harness.RunAllTimers()

    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys())
  end)

  it("orders rows that sort alike by item ID, then variant number", function()
    setfenv(1, environment)
    AddItem("equip:300:9", { lastSeen = NOW - 20 * DAY })
    AddItem("equip:300:200", { lastSeen = NOW - 20 * DAY })
    OpenDatabaseTab()
    harness.RunAllTimers()

    -- By link text, variant 12722 would come before 9.
    assert.are.same({ "100", "400", "200", "equip:300:9", "equip:300:200", "equip:300:12722" }, VisibleKeys())
    components.headers["Typical"]:Click()
    assert.are.same({ "200", "400", "100", "equip:300:9", "equip:300:200", "equip:300:12722" }, VisibleKeys())
  end)

  describe("with thousands of rows", function()
    local longestSort

    before_each(function()
      setfenv(1, environment)
      for index = 1, 5000 do
        local itemID = 1000 + (index * 7919) % 30000
        AddItem(tostring(itemID), {
          lastSeen = NOW,
          -- Few enough prices that many tie, and some without one.
          market = index % 10 > 0 and { value = (index * 31) % 700 + 1, isUncertain = false, reasons = {} } or nil,
        })
        harness.itemInfo[itemID] = { "Item " .. (index * 37) % 900, "item:" .. itemID, 1, 1, 1, "", "", 20, "", 1, 1 }
      end
      -- The fake database sorts its keys, which would count as the addon's own.
      harness.ns.Database.GetItemKeys = function()
        local keys = {}
        for dbKey in pairs(harness.databaseItems) do
          keys[#keys + 1] = dbKey
        end
        return keys
      end
      longestSort = 0
      local sort = table.sort
      environment.table = setmetatable({
        sort = function(list, ...)
          longestSort = math.max(longestSort, #list)
          return sort(list, ...)
        end,
      }, { __index = table })
    end)

    local function ListedRows()
      local listed = {}
      for offset = 0, #components.scrollBox.dataProvider.elements - 1, 16 do
        components.scrollBox:SetScrollOffset(offset)
        for _, row in ipairs(components.scrollBox.frames) do
          if row:IsShown() then
            listed[#listed + 1] = row.item
          end
        end
      end
      return listed
    end

    local function AssertOrdered(isBefore)
      local listed = ListedRows()
      assert.are.equal(5004, #listed)
      for index = 2, #listed do
        assert(isBefore(listed[index - 1], listed[index]), "row " .. index .. " follows the one before it")
      end
    end

    -- Larger values first, those without one last, and ties by item ID.
    local function PriciestFirst(left, right)
      local value = harness.ns.DatabaseIndex.Field.marketValue
      local leftValue, rightValue = left[value] or -1, right[value] or -1
      return leftValue > rightValue or (leftValue == rightValue and left.itemID < right.itemID)
    end

    it("sorts them a run at a time before they show", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      harness.RunAllTimers()
      assert(longestSort <= 2048, "sorted " .. longestSort .. " at once")
      AssertOrdered(PriciestFirst)
    end)

    it("sorts names a run at a time too", function()
      setfenv(1, environment)
      ARBITRAGE_CONFIG.databaseColumns = { sortKey = "item", sortAscending = false }
      OpenDatabaseTab()
      harness.RunAllTimers()
      assert(longestSort <= 2048, "sorted " .. longestSort .. " at once")
      local name = harness.ns.DatabaseIndex.Field.searchName
      AssertOrdered(function(left, right)
        local leftName, rightName = left[name] or "", right[name] or ""
        return leftName > rightName or (leftName == rightName and left.itemID < right.itemID)
      end)
    end)

    it("keeps the order they were sorted in when only craft costs change meanwhile", function()
      setfenv(1, environment)
      harness.SetProfileStep(1)
      OpenDatabaseTab()
      harness.RunTimers()
      harness.ns.DatabaseIndex.InvalidateCrafts()
      harness.SetProfileStep(0)
      harness.RunAllTimers()
      assert(longestSort <= 2048, "sorted " .. longestSort .. " at once")
      AssertOrdered(PriciestFirst)
    end)

    it("shows the sort chosen while the rows were being sorted by another", function()
      setfenv(1, environment)
      local RowsRead = CountRowsRead()
      harness.SetProfileStep(0.5)
      OpenDatabaseTab()
      while RowsRead() < 5004 do
        harness.SetProfileStep(RowsRead() < 4950 and 0.5 or 10)
        harness.RunTimers()
      end
      harness.RunTimers()
      harness.RunTimers()
      assert.are.equal("Reading the price database...", EmptyMessage())
      components.headers["Typical"]:Click()

      harness.SetProfileStep(0)
      harness.RunAllTimers()
      AssertOrdered(function(left, right)
        local value = harness.ns.DatabaseIndex.Field.marketValue
        local leftValue, rightValue = left[value] or math.huge, right[value] or math.huge
        return leftValue < rightValue or (leftValue == rightValue and left.itemID < right.itemID)
      end)
    end)
  end)

  it("orders thousands of rows by item ID, sorting them a run at a time", function()
    setfenv(1, environment)
    -- Item IDs from 1 to 5 digits, so text order and number order differ.
    for index = 1, 5000 do
      AddItem(tostring(1 + (index * 7919) % 30000), { lastSeen = NOW })
    end
    OpenDatabaseTab()
    harness.RunAllTimers()

    local rows = harness.ns.DatabaseIndex.Peek()
    assert(#rows > 4096, "holds more than two runs of keys")
    for index = 2, #rows do
      assert(rows[index - 1].itemID <= rows[index].itemID, "row " .. index .. " follows the one before it")
    end
  end)

  it("shows the item's own tooltip and explains uncertain prices on hover", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    local sword = FindRow("equip:300:12722")
    sword.scripts.OnEnter(sword)
    assert.are.equal("item:300::::::::1:1485:::1:12722", GameTooltip.hyperlink)
    sword.scripts.OnLeave(sword)

    local ironBar = FindRow("200")
    ironBar.scripts.OnEnter(ironBar)
    assert.are.equal("item:200", GameTooltip.hyperlink)
    assert.are.equal("Estimate: limited scans", harness.tooltipLines[#harness.tooltipLines])
    ironBar.scripts.OnLeave(ironBar)

    local herb = FindRow("400")
    herb.scripts.OnEnter(herb)
    assert.are.equal("Typical Craft Cost estimate: limited days", harness.tooltipLines[#harness.tooltipLines])
  end)

  it("adds any item to the shopping list from its menu or its details, counting items", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    -- A random-enchant sword goes on the list as its item.
    FindRow("equip:300:12722"):Click("RightButton")
    local menu = harness.contextMenus[#harness.contextMenus]
    assert.are.equal("Add to Shopping List", menu.entries[1].label)
    menu.entries[1].Pick()
    assert.are.equal(1, harness.ns.ShoppingList.GetItemCount(300))

    local count, addButton
    for _, frame in ipairs(harness.createdFrames) do
      local details = frame.parent and frame.parent.parent
      if details and details.template == "PortraitFrameTemplate" and details.parent == content then
        if frame.template == "NumericInputSpinnerTemplate" then
          count = frame
        elseif frame.text == "Add to List" then
          addButton = frame
        end
      end
    end
    local function Shown(text, parent)
      for _, fontString in ipairs(harness.createdFontStrings) do
        if fontString.text == text and (fontString.parent == parent or fontString:IsVisible()) then
          return true
        end
      end
      return false
    end

    -- Its details add any item, whether or not a character can make it.
    FindRow("200"):Click()
    assert.is_true(count.parent:IsShown())
    assert.is_true(Shown("Items", count.parent), "counts items, not crafts")
    count:Type("20")
    count:PressEnter()
    addButton:Click()
    assert.are.equal(20, harness.ns.ShoppingList.GetItemCount(200))
    assert.is_true(Shown("On Shopping List"))
    assert.is_true(Shown("20"))
    assert.are.equal(0, harness.ns.ShoppingList.GetCount(200), "isn't a craft")
  end)

  it("searches item names regardless of case and matches item IDs", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    components.searchBox:Type("FLA")
    assert.are.same({ "100" }, VisibleKeys())

    components.searchBox:Type(" bear ")
    assert.are.same({ "equip:300:12722" }, VisibleKeys())

    components.searchBox:Type("200")
    assert.are.same({ "200" }, VisibleKeys())

    components.searchBox:Type("400")
    assert.are.same({ "400" }, VisibleKeys())

    components.searchBox:Type("zzz")
    assert.are.same({}, VisibleKeys())
    assert.are.equal("No items match the current search and filters.", EmptyMessage())

    components.searchBox:SetText("")
    assert.are.equal(4, #VisibleKeys())
    assert.is_nil(EmptyMessage())
  end)

  it("filters and searches without sorting the list again", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    local sort = table.sort
    local sorts = 0
    environment.table = setmetatable({
      sort = function(...)
        sorts = sorts + 1
        return sort(...)
      end,
    }, { __index = table })

    components.searchBox:Type("fla")
    components.searchBox:Type("")
    harness.ns.DatabasePanel.Refresh()
    assert.are.equal(0, sorts)

    components.headers["Typical Craft Cost"]:Click()
    assert.are.equal(1, sorts)
    environment.table = nil
  end)

  it("requests missing names a batch per frame and finds items once their names load", function()
    setfenv(1, environment)
    for itemID = 500, 619 do
      AddItem(tostring(itemID), { lastSeen = NOW - DAY })
    end
    OpenDatabaseTab()

    local function CountRequested(first, last)
      local seen = {}
      local count = 0
      for _, itemID in ipairs(harness.requestedItemIDs) do
        if itemID >= first and itemID <= last and not seen[itemID] then
          seen[itemID] = true
          count = count + 1
        end
      end
      return count
    end

    harness.RunTimers()
    assert(CountRequested(500, 619) < 120, "spreads name requests across frames")
    harness.RunAllTimers()
    assert.are.equal(120, CountRequested(500, 619))
    assert.are.equal(1, CountRequested(400, 400))

    components.searchBox:Type("herb")
    assert.are.same({}, VisibleKeys())

    harness.itemInfo[400] = { "Mystery Herb", "item:400", 1, 1, 1, "", "", 20, "", 4000 }
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", 400, true)
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", 501, false)
    harness.RunAllTimers()
    assert.are.same({ "400" }, VisibleKeys())
    assert.are.equal("Mystery Herb", FindRow("400").itemName.text)
  end)

  it("keeps waiting for a name if a notification arrives before the name is available", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()
    components.searchBox:Type("herb")

    harness.FireEvent("ITEM_DATA_LOAD_RESULT", 400, true)
    harness.RunAllTimers()
    assert.are.same({}, VisibleKeys())

    harness.itemInfo[400] = { "Mystery Herb", "item:400", 1, 1, 1, "", "", 20, "", 4000 }
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", 400, true)
    harness.RunAllTimers()
    assert.are.same({ "400" }, VisibleKeys())
  end)

  it("asks again for names still missing when the database is reread", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    local function CountRequests()
      local count = 0
      for _, itemID in ipairs(harness.requestedItemIDs) do
        count = count + (itemID == 400 and 1 or 0)
      end
      return count
    end
    local before = CountRequests()
    harness.ns.DatabaseIndex.Invalidate()
    harness.RunAllTimers()
    assert.are.equal(before + 1, CountRequests())
  end)

  it("does not refresh a search for unrelated or unsearched name loads", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()

    harness.FireEvent("GET_ITEM_INFO_RECEIVED", 999, true)
    assert.are.equal(0, #harness.timers)

    harness.itemInfo[400] = { "Mystery Herb", "item:400", 1, 1, 1, "", "", 20, "", 4000 }
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", 400, true)
    assert.are.equal(0, #harness.timers)
  end)

  it("builds rows a few at a time and keeps showing the previous rows while a scan is read", function()
    setfenv(1, environment)
    harness.SetProfileStep(10)
    OpenDatabaseTab()
    harness.RunTimers()
    assert.are.equal("Reading the price database...", EmptyMessage())
    assert(harness.RunAllTimers() >= 3, "spreads the build across frames")
    assert.are.equal(4, #VisibleKeys())

    harness.marketValues["100"] = { value = 9000, scanCount = 7, isUncertain = false, reasons = {} }
    harness.ns.DatabaseIndex.Invalidate()
    assert.are.equal("50s 00c", harness.PlainMoney(FindRow("100").marketValue.text))

    harness.RunAllTimers()
    assert.are.equal("90s 00c", harness.PlainMoney(FindRow("100").marketValue.text))
  end)

  it("waits until the tab is shown to reread a changed database", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()
    _G.ArbitrageWindow.Tabs[1]:Click()

    harness.marketValues["100"] = { value = 9000, scanCount = 7, isUncertain = false, reasons = {} }
    harness.ns.DatabaseIndex.Invalidate()
    assert.are.equal(0, #harness.timers)

    _G.ArbitrageWindow.Tabs[2]:Click()
    harness.RunAllTimers()
    assert.are.equal("90s 00c", harness.PlainMoney(FindRow("100").marketValue.text))
  end)

  it("lets go of rows that go out of date while the tab is hidden, keeping the chosen item", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()
    FindRow("100"):Click()
    _G.ArbitrageWindow.Tabs[1]:Click()

    harness.ns.DatabaseIndex.Invalidate()
    assert.is_nil(harness.ns.DatabaseIndex.Peek())
    assert.are.equal(0, #components.scrollBox.dataProvider.elements, "the table holds none either")

    _G.ArbitrageWindow.Tabs[2]:Click()
    assert.are.equal("Reading the price database...", EmptyMessage())
    harness.RunAllTimers()
    assert.is_true(FindRow("100").selectedHighlight:IsShown())
  end)

  it("stops reading while the tab is hidden and picks up where it left off", function()
    setfenv(1, environment)
    local RowsRead = CountRowsRead()
    harness.SetProfileStep(10)
    OpenDatabaseTab()
    repeat
      harness.RunTimers()
    until RowsRead() == 2
    _G.ArbitrageWindow.Tabs[1]:Click()
    harness.RunAllTimers()
    assert.are.equal(2, RowsRead())

    _G.ArbitrageWindow.Tabs[2]:Click()
    assert.are.equal("Reading the price database...", EmptyMessage())
    harness.RunAllTimers()
    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys())
    assert.are.equal(4, RowsRead(), "reads each row once")
  end)

  it("asks for no item data while the tab is hidden, then asks for the rest", function()
    setfenv(1, environment)
    for itemID = 500, 619 do
      AddItem(tostring(itemID), { lastSeen = NOW - DAY })
    end
    OpenDatabaseTab()
    harness.RunTimers()
    _G.ArbitrageWindow.Tabs[1]:Click()
    local requested = #harness.requestedItemIDs
    harness.RunAllTimers()
    assert.are.equal(requested, #harness.requestedItemIDs)

    _G.ArbitrageWindow.Tabs[2]:Click()
    harness.RunAllTimers()
    local seen = {}
    for _, itemID in ipairs(harness.requestedItemIDs) do
      seen[itemID] = true
    end
    for itemID = 500, 619 do
      assert.is_true(seen[itemID] == true, "asks for " .. itemID)
    end
  end)

  it("lets go of the old rows when the tab is hidden partway through a reread", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    harness.RunAllTimers()
    harness.marketValues["100"] = { value = 9000, scanCount = 7, isUncertain = false, reasons = {} }
    harness.ns.DatabaseIndex.Invalidate()
    _G.ArbitrageWindow.Tabs[1]:Click()

    harness.RunAllTimers()
    assert.is_nil(harness.ns.DatabaseIndex.Peek())
    assert.are.equal(0, #components.scrollBox.dataProvider.elements)

    _G.ArbitrageWindow.Tabs[2]:Click()
    harness.RunAllTimers()
    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys())
    assert.are.equal("90s 00c", harness.PlainMoney(FindRow("100").marketValue.text))
  end)

  it("keeps rows it has read when the tab hides while their gear stats are still to come", function()
    setfenv(1, environment)
    OpenDatabaseTab()
    repeat
      harness.RunTimers()
    until harness.ns.DatabaseIndex.Get().rows
    _G.ArbitrageWindow.Tabs[1]:Click()
    harness.RunAllTimers()

    _G.ArbitrageWindow.Tabs[2]:Click()
    assert.are.same({ "100", "400", "200", "equip:300:12722" }, VisibleKeys(), "shows them at once")
    harness.itemStats["item:300::::::::1:1485:::1:12722"] = { ITEM_MOD_STRENGTH_SHORT = 5 }
    harness.RunAllTimers()
    assert.is_true(harness.ns.DatabaseIndex.Get().facets.stats.ITEM_MOD_STRENGTH_SHORT)
  end)

  describe("when a vendor's prices or a character's recipes change", function()
    local reads

    before_each(function()
      setfenv(1, environment)
      reads = 0
      local GetItemKeys = harness.ns.Database.GetItemKeys
      harness.ns.Database.GetItemKeys = function()
        reads = reads + 1
        return GetItemKeys()
      end
    end)

    -- Reads on until this many rows' crafts are priced, a step a frame.
    local function ReadRows(count)
      harness.SetProfileStep(10)
      local GetCost, priced = harness.ns.Crafting.GetCostForItemID, 0
      harness.ns.Crafting.GetCostForItemID = function(...)
        priced = priced + 1
        return GetCost(...)
      end
      while priced < count do
        harness.RunTimers()
      end
      harness.ns.Crafting.GetCostForItemID = GetCost
    end

    local function CraftCosts()
      local costs = {}
      for _, row in ipairs(components.scrollBox.frames) do
        if row:IsShown() then
          costs[row.item.dbKey] = harness.PlainMoney(row.craftCost.text)
        end
      end
      return costs
    end

    -- The flask gets cheaper, nobody makes the bar any more, and the sword gains a recipe.
    local function ChangeCrafts()
      harness.craftingCosts[100] = { cost = 4000, isUncertain = true, reasons = { "limited days" }, leaves = {} }
      harness.craftingCosts[200] = nil
      harness.craftingCosts[300] = { cost = 9900, isUncertain = false, reasons = {}, leaves = {} }
      harness.ns.DatabaseIndex.InvalidateCrafts()
    end
    local CHANGED = { ["100"] = "40s 00c", ["200"] = "—", ["equip:300:12722"] = "99s 00c", ["400"] = "75s 11c" }

    it("shows the new craft costs at once without reading the database again", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      harness.RunAllTimers()
      ChangeCrafts()

      assert.are.same(CHANGED, CraftCosts())
      assert.are.equal(0.82, FindRow("100").craftCost.textColor[2], "marks a cost that became an estimate")
      assert.are.equal(0, #harness.timers, "has nothing left to do")
      assert.are.equal(1, reads)
    end)

    it("sorts and filters by the new craft costs", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      harness.RunAllTimers()
      components.headers["Typical Craft Cost"]:Click()
      assert.are.same({ "400", "100", "200", "equip:300:12722" }, VisibleKeys())
      ChangeCrafts()
      assert.are.same({ "equip:300:12722", "400", "100", "200" }, VisibleKeys())

      ARBITRAGE_CONFIG.databaseFilters = { craftable = true }
      harness.ns.DatabaseFilters.Init()
      harness.ns.DatabasePanel.Refresh()
      assert.are.same({ "equip:300:12722", "400", "100" }, VisibleKeys())
      harness.craftingCosts[400] = nil
      harness.ns.DatabaseIndex.InvalidateCrafts()
      assert.are.same({ "equip:300:12722", "100" }, VisibleKeys())
    end)

    it("prices nothing while the tab is hidden, then catches up as it shows", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      harness.RunAllTimers()
      _G.ArbitrageWindow.Tabs[1]:Click()
      local GetCost, lookups = harness.ns.Crafting.GetCostForItemID, 0
      harness.ns.Crafting.GetCostForItemID = function(...)
        lookups = lookups + 1
        return GetCost(...)
      end
      ChangeCrafts()
      harness.ns.DatabaseIndex.InvalidateCrafts()
      assert.are.equal(0, lookups)

      _G.ArbitrageWindow.Tabs[2]:Click()
      assert.are.same(CHANGED, CraftCosts())
      assert.is_true(lookups > 0)
      assert.are.equal(1, reads)
    end)

    it("prices rows already read when they change partway through a read", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      ReadRows(2)
      ChangeCrafts()
      assert.are.equal("Reading the price database...", EmptyMessage())

      harness.RunAllTimers()
      assert.are.same(CHANGED, CraftCosts())
      assert.are.equal(1, reads, "without starting over")
    end)

    it("sorts by costs that changed as the rows were being sorted", function()
      setfenv(1, environment)
      ARBITRAGE_CONFIG.databaseColumns = { sortKey = "craftCost", sortAscending = false }
      OpenDatabaseTab()
      ReadRows(4)
      ChangeCrafts()
      harness.RunAllTimers()
      assert.are.same({ "equip:300:12722", "400", "100", "200" }, VisibleKeys())
    end)

    it("prices the new rows, not only the old ones showing, when a reread is under way", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      harness.RunAllTimers()
      harness.ns.DatabaseIndex.Invalidate()
      ReadRows(2)
      ChangeCrafts()

      harness.RunAllTimers()
      assert.are.same(CHANGED, CraftCosts())
      assert.are.equal(2, reads)
    end)

    it("still reads a scan's prices when a vendor visit follows it", function()
      setfenv(1, environment)
      OpenDatabaseTab()
      harness.RunAllTimers()
      _G.ArbitrageWindow.Tabs[1]:Click()
      harness.marketValues["100"] = { value = 9000, scanCount = 7, isUncertain = false, reasons = {} }
      harness.ns.DatabaseIndex.Invalidate()
      ChangeCrafts()

      _G.ArbitrageWindow.Tabs[2]:Click()
      harness.RunAllTimers()
      assert.are.equal("90s 00c", harness.PlainMoney(FindRow("100").marketValue.text))
      assert.are.same(CHANGED, CraftCosts())
    end)
  end)

  it("explains an empty database", function()
    setfenv(1, environment)
    for dbKey in pairs(harness.databaseItems) do
      harness.databaseItems[dbKey] = nil
    end
    harness.databaseStatus.latestScan = nil
    OpenDatabaseTab()
    harness.RunAllTimers()

    assert.are.equal(
      "No Auction House scan data. Run a full scan at the Auction House to fill the database.",
      EmptyMessage()
    )
  end)
end)
