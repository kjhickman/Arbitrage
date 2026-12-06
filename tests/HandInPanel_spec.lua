local NewEnvironment = dofile("tests/support/Environment.lua")

describe("HandInPanel", function()
  -- Apprentice Ingots and Apprentice Fabrics pay 10 Favor; Apprentice Ore and Curiosities pay 5.
  local INGOTS, FABRICS, ORE, CURIOSITIES = 248703, 248702, 248683, 248685
  local BRONZE_BAR, CURED_LIGHT_HIDE, COPPER_ORE = 2841, 4231, 2770
  local SHOT_WRIT, FROST_WRIT, SHOT, FROST_POTION = 264037, 264056, 8069, 6050
  local SHOT_QUEST, FROST_QUEST = 94237, 94256
  local SHOT_POUCH, FROST_POUCH = 3496, 7498
  local environment
  local harness
  local content
  local components

  local function Filled(key, reward, coin, materialID, quantity, unitPrice, containerPrice, reasons)
    local cost = quantity * unitPrice
    return {
      fill = {
        recipeKey = key,
        cost = cost,
        reasons = reasons or {},
        isUncertain = reasons ~= nil,
        leaves = { [materialID] = { itemID = materialID, quantity = quantity, price = unitPrice, source = "auction" } },
      },
      material = { itemID = materialID, quantity = quantity },
      container = containerPrice,
      fillPerReward = (cost - coin) / reward,
      buyAndFillPerReward = containerPrice and (containerPrice + cost - coin) / reward,
      isUncertain = reasons ~= nil,
      reasons = reasons or {},
    }
  end

  local function CrateFill(crateID, favor, materialID, quantity, unitPrice, cratePrice, reasons)
    local key = ("waylaid:%d:%d"):format(crateID, materialID)
    return Filled(key, favor, favor * 50, materialID, quantity, unitPrice, cratePrice, reasons)
  end

  local function Contains(list, value)
    for _, entry in ipairs(list) do
      if entry == value then
        return true
      end
    end
    return false
  end

  local function Unpriced()
    return { isUncertain = false, reasons = {} }
  end

  local function AddCrate(itemID, name, favor, current, typical)
    harness.itemInfo[itemID] = { "Waylaid Crate: " .. name, "item:" .. itemID, 1, 1, 1, "", "", 20, "", itemID, 0 }
    harness.handIns[itemID] = {
      kind = "crate",
      reward = favor,
      coin = favor * 50,
      current = current,
      typical = typical or Unpriced(),
    }
  end

  local function AddWrit(itemID, questID, name, rep, coin, current)
    harness.itemInfo[itemID] = { "Craftsman's Writ: " .. name, "item:" .. itemID, 1, 1, 1, "", "", 20, "", itemID, 0 }
    harness.handIns[itemID] =
      { kind = "writ", questID = questID, reward = rep, coin = coin, current = current, typical = Unpriced() }
  end

  local function OpenTab(index)
    harness.ns.Window.Toggle()
    environment.ArbitrageWindow.Tabs[index]:Click()
    content = harness.GetWindowContents()[index]
    components = harness.FindComponents(content)
    harness.RunAllTimers()
  end

  local function VisibleNames()
    local names = {}
    for _, row in ipairs(components.scrollBox.frames) do
      if row:IsShown() then
        names[#names + 1] = row.itemName.text
      end
    end
    return names
  end

  local function FindRow(itemID)
    for _, row in ipairs(components.scrollBox.frames) do
      if row:IsShown() and row.item.itemID == itemID then
        return row
      end
    end
    error("no visible row for " .. itemID)
  end

  -- A row's cells, in column order, with coins as letters.
  local function Cells(itemID)
    local row = FindRow(itemID)
    local cells = {}
    for _, key in ipairs({ "reward", "fill", "container", "fillPerReward", "buyAndFillPerReward" }) do
      cells[#cells + 1] = harness.PlainMoney(row[key].text)
    end
    return cells
  end

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    local NewHarness = assert(loadfile("tests/support/AuctionHouseHarness.lua"), "loads AuctionHouseHarness.lua")()
    harness = NewHarness()
    harness.itemInfo[BRONZE_BAR] = { "Bronze Bar", "item:2841", 1, 1, 1, "", "", 20, "", 2841, 0 }
    harness.itemInfo[CURED_LIGHT_HIDE] = { "Cured Light Hide", "item:4231", 1, 1, 1, "", "", 20, "", 4231, 0 }
    harness.itemInfo[COPPER_ORE] = { "Copper Ore", "item:2770", 1, 1, 1, "", "", 20, "", 2770, 0 }

    AddCrate(INGOTS, "Apprentice Ingots", 10, CrateFill(INGOTS, 10, BRONZE_BAR, 10, 150, 1500))
    AddCrate(FABRICS, "Apprentice Fabrics", 10, CrateFill(FABRICS, 10, CURED_LIGHT_HIDE, 2, 100, 5000))
    AddCrate(ORE, "Apprentice Ore", 5, Unpriced(), CrateFill(ORE, 5, COPPER_ORE, 20, 30, 100, { "prices swing a lot" }))
    AddCrate(CURIOSITIES, "Apprentice Curiosities", 5, Unpriced())
  end)

  it("lists every crate, cheapest to buy and fill for each Favor first", function()
    setfenv(1, environment)
    OpenTab(4)

    assert.is_not_nil(harness.FindFontString("Waylaid Crates"), "titles the panel")
    assert.are.same(
      { "Apprentice Ingots", "Apprentice Fabrics", "Apprentice Ore", "Apprentice Curiosities" },
      VisibleNames(),
      "names leave out what every crate's starts with, and crates without a cost go last"
    )
    assert.are.same({ "10", "10 Bronze Bar", "15s 00c", "1s 00c", "2s 50c" }, Cells(INGOTS))
    assert.are.same({ "10", "2 Cured Light Hide", "50s 00c", "-30c", "4s 70c" }, Cells(FABRICS))
    assert.are.same({ "5", "20 Copper Ore", "—", "—", "—" }, Cells(ORE), "fills with the Typical bundle")
    assert.are.same({ "5", "—", "—", "—", "—" }, Cells(CURIOSITIES))

    components.headers["Fill / Favor"]:Click()
    assert.are.same(
      { "Apprentice Fabrics", "Apprentice Ingots", "Apprentice Ore", "Apprentice Curiosities" },
      VisibleNames(),
      "sorts costs cheapest first when their header is clicked"
    )
  end)

  it("prices crates only while the tab can be seen", function()
    setfenv(1, environment)
    harness.ns.Window.Toggle()
    assert.are.equal(0, harness.GetHandInPriceCalls("crate"))

    environment.ArbitrageWindow.Tabs[4]:Click()
    assert.are.equal(4, harness.GetHandInPriceCalls("crate"))
    harness.ns.HandInPanel.Refresh()
    assert.are.equal(8, harness.GetHandInPriceCalls("crate"), "prices change while it shows")

    environment.ArbitrageWindow.Tabs[1]:Click()
    harness.ns.HandInPanel.Refresh()
    assert.are.equal(8, harness.GetHandInPriceCalls("crate"))
    environment.ArbitrageWindow.Tabs[4]:Click()
    assert.are.equal(12, harness.GetHandInPriceCalls("crate"), "catches up as it shows")
  end)

  it("keeps crates at full opacity after a quest turn-in", function()
    setfenv(1, environment)
    OpenTab(4)
    harness.completedQuests[SHOT_QUEST] = true
    harness.FireEvent("QUEST_TURNED_IN", SHOT_QUEST, 0, 0)
    harness.RunAllTimers()

    for _, itemID in ipairs({ INGOTS, FABRICS, ORE, CURIOSITIES }) do
      assert.are.equal(1, FindRow(itemID).alpha)
    end
  end)

  it("adds filling a crate with its cheapest bundle to the shopping list from its menu", function()
    setfenv(1, environment)
    for key, crateID, materialID, quantity in
      ([[waylaid:248703:2841 248703 2841 10 waylaid:248683:2770 248683 2770 20]]):gmatch("(%S+) (%d+) (%d+) (%d+)")
    do
      harness.fillRecipes[key] = {
        recipeKey = key,
        outputItemID = tonumber(crateID),
        outputQuantity = 1,
        reagents = {
          { itemID = tonumber(crateID), quantity = 1 },
          { itemID = tonumber(materialID), quantity = tonumber(quantity) },
        },
      }
    end
    OpenTab(4)

    FindRow(INGOTS):Click("RightButton")
    local menu = harness.contextMenus[#harness.contextMenus]
    assert.are.equal("Add to Shopping List", menu.entries[1].label)
    menu.entries[1].Pick()
    assert.are.equal(1, harness.ns.ShoppingList.GetCount(INGOTS))
    assert.are.equal("waylaid:248703:2841", harness.ns.ShoppingList.GetCrafts()[1].recipeKey)
    local request = harness.choiceRequests[#harness.choiceRequests]
    assert.are.same({ INGOTS, "waylaid:248703:2841", true }, { request.itemID, request.recipeKey, request.atBuyout })

    local materials = {}
    for _, row in ipairs(harness.ns.ShoppingList.GetMaterials().rows) do
      materials[#materials + 1] = row.name .. " x" .. row.need
    end
    assert.are.same({ "Bronze Bar x10", "Waylaid Crate: Apprentice Ingots x1" }, materials)

    FindRow(ORE):Click("RightButton")
    harness.contextMenus[#harness.contextMenus].entries[1].Pick()
    request = harness.choiceRequests[#harness.choiceRequests]
    assert.are.same(
      { ORE, "waylaid:248683:2770", false },
      { request.itemID, request.recipeKey, request.atBuyout },
      "a crate filled at Typical prices makes its choices at them"
    )

    FindRow(CURIOSITIES):Click("RightButton")
    menu = harness.contextMenus[#harness.contextMenus]
    assert.is_false(menu.entries[1]:IsEnabled(), "with no bundle priced, there's nothing to fill it with")
    menu.entries[1].Pick()
    assert.are.equal(0, harness.ns.ShoppingList.GetCount(CURIOSITIES))
  end)

  it("shows what handing a crate in pays and what filling it takes", function()
    setfenv(1, environment)
    OpenTab(4)

    local ingots = FindRow(INGOTS)
    ingots.scripts.OnEnter(ingots)
    assert.are.equal("item:248703", GameTooltip.hyperlink)
    assert.is_true(Contains(harness.tooltipLines, "Hand it in for 10 Merchant's Favor and 500c."))
    assert.is_true(Contains(harness.tooltipLines, "Fill with 10 Bronze Bar at Current prices:"))
    assert.are.same({ "10 Bronze Bar", "1500c" }, harness.tooltipDoubleLines[#harness.tooltipDoubleLines])
    ingots.scripts.OnLeave(ingots)

    local ore = FindRow(ORE)
    ore.scripts.OnEnter(ore)
    assert.is_true(Contains(harness.tooltipLines, "Fill with 20 Copper Ore at Typical prices:"))
    assert.are.equal("Typical estimate: prices swing a lot", harness.tooltipLines[#harness.tooltipLines])
  end)

  it("names a bundle's material once the game loads it without checking prices again", function()
    setfenv(1, environment)
    local bronze = harness.itemInfo[BRONZE_BAR]
    harness.itemInfo[BRONZE_BAR] = nil
    OpenTab(4)
    assert.are.equal("10 Item #2841", FindRow(INGOTS).fill.text)
    assert.is_true(Contains(harness.requestedItemIDs, BRONZE_BAR))
    local priceCalls = harness.GetHandInPriceCalls("crate")

    harness.itemInfo[BRONZE_BAR] = bronze
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", BRONZE_BAR, true)
    harness.RunAllTimers()
    assert.are.equal("10 Bronze Bar", FindRow(INGOTS).fill.text)
    assert.are.equal(priceCalls, harness.GetHandInPriceCalls("crate"))

    environment.ArbitrageWindow.Tabs[1]:Click()
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", BRONZE_BAR, true)
    assert.are.equal(0, #harness.timers, "the tab stops listening while hidden")
  end)

  describe("Writs tab", function()
    before_each(function()
      setfenv(1, environment)
      harness.itemInfo[SHOT] = { "Crafted Solid Shot", "item:8069", 1, 1, 1, "", "", 200, "", 8069, 0 }
      harness.itemInfo[FROST_POTION] = { "Frost Protection Potion", "item:6050", 1, 1, 1, "", "", 20, "", 6050, 0 }
      AddWrit(
        SHOT_WRIT,
        SHOT_QUEST,
        "Crafted Solid Shot",
        75,
        SHOT_POUCH,
        Filled("writ:264037", 75, SHOT_POUCH, SHOT, 200, 12, 600)
      )
      AddWrit(
        FROST_WRIT,
        FROST_QUEST,
        "Frost Protection Potion",
        125,
        FROST_POUCH,
        Filled("writ:264056", 125, FROST_POUCH, FROST_POTION, 1, 1250, 2500)
      )
    end)

    it("shows reputation and ranks writs by the cost to buy and fill each one per reputation", function()
      setfenv(1, environment)
      OpenTab(5)

      assert.is_not_nil(harness.FindFontString("Craftsman's Writs"))
      assert.is_not_nil(components.headers.Rep)
      assert.are.same({ "Frost Protection Potion", "Crafted Solid Shot" }, VisibleNames())
      assert.are.same({ "125", "1 Frost Protection Potion", "25s 00c", "-50c", "-30c" }, Cells(FROST_WRIT))
      assert.are.same({ "75", "200 Crafted Solid Shot", "6s 00c", "-15c", "-7c" }, Cells(SHOT_WRIT))

      local row = FindRow(FROST_WRIT)
      row.scripts.OnEnter(row)
      assert.are.equal("item:264056", GameTooltip.hyperlink)
      assert.are.equal(
        "Hand it in for 125 reputation and a Coin Pouch worth 7498c on average. Each writ counts once a day.",
        harness.tooltipLines[2]
      )
      assert.are.equal("Fill with 1 Frost Protection Potion at Current prices:", harness.tooltipLines[3])
    end)

    it("ranks writs by exact costs when both columns show the same whole copper", function()
      setfenv(1, environment)
      AddWrit(
        FROST_WRIT,
        FROST_QUEST,
        "Frost Protection Potion",
        125,
        FROST_POUCH,
        Filled("writ:264056", 125, FROST_POUCH, FROST_POTION, 1, 5650, 1000)
      )
      OpenTab(5)

      local cheapestFirst = { "Frost Protection Potion", "Crafted Solid Shot" }
      assert.are.same(cheapestFirst, VisibleNames(), "Buy + Fill / Rep sorts by the cost before rounding")
      components.headers["Fill / Rep"]:Click()
      assert.are.same(cheapestFirst, VisibleNames(), "Fill / Rep sorts by the cost before rounding")
      assert.are.same({ "125", "1 Frost Protection Potion", "10s 00c", "-15c", "-7c" }, Cells(FROST_WRIT))
      assert.are.same({ "75", "200 Crafted Solid Shot", "6s 00c", "-15c", "-7c" }, Cells(SHOT_WRIT))
    end)

    it("dims a writ handed in today and explains when it counts again", function()
      setfenv(1, environment)
      harness.completedQuests[FROST_QUEST] = true
      OpenTab(5)

      local frost = FindRow(FROST_WRIT)
      assert.is_true(frost.alpha > 0 and frost.alpha < 1)
      assert.are.equal(1, FindRow(SHOT_WRIT).alpha)
      assert.are.same({ "Frost Protection Potion", "Crafted Solid Shot" }, VisibleNames())

      frost.scripts.OnEnter(frost)
      assert.is_true(Contains(harness.tooltipLines, "You handed this in today. It counts again after the daily reset."))
    end)

    it("dims a writ turned in while the tab is open without checking prices again", function()
      setfenv(1, environment)
      OpenTab(5)
      assert.are.equal(1, FindRow(FROST_WRIT).alpha)
      local priceCalls = harness.GetHandInPriceCalls("writ")

      harness.completedQuests[FROST_QUEST] = true
      harness.FireEvent("QUEST_TURNED_IN", FROST_QUEST, 0, 0)
      harness.RunAllTimers()

      local frost = FindRow(FROST_WRIT)
      assert.is_true(frost.alpha > 0 and frost.alpha < 1)
      assert.are.equal(1, FindRow(SHOT_WRIT).alpha)
      assert.are.equal(priceCalls, harness.GetHandInPriceCalls("writ"))
    end)

    it("restores full opacity when scrolling reuses a dimmed row for another writ", function()
      setfenv(1, environment)
      harness.completedQuests[FROST_QUEST] = true
      OpenTab(5)
      local reused = FindRow(FROST_WRIT)
      assert.is_true(reused.alpha > 0 and reused.alpha < 1)

      components.scrollBox:SetScrollOffset(1)

      assert.are.equal(reused, FindRow(SHOT_WRIT))
      assert.are.equal(1, reused.alpha)
    end)

    it("checks for turn-ins when reopened and stops listening while hidden", function()
      setfenv(1, environment)
      OpenTab(5)
      local tabs = environment.ArbitrageWindow.Tabs
      tabs[1]:Click()
      harness.RunAllTimers()

      harness.completedQuests[FROST_QUEST] = true
      harness.FireEvent("QUEST_TURNED_IN", FROST_QUEST, 0, 0)
      assert.are.equal(0, #harness.timers)

      tabs[5]:Click()
      local frost = FindRow(FROST_WRIT)
      assert.is_true(frost.alpha > 0 and frost.alpha < 1)
    end)

    it("adds a writ and its full request to the shopping list even after handing it in today", function()
      setfenv(1, environment)
      local key = "writ:264037"
      harness.fillRecipes[key] = {
        recipeKey = key,
        outputItemID = SHOT_WRIT,
        outputQuantity = 1,
        reagents = { { itemID = SHOT_WRIT, quantity = 1 }, { itemID = SHOT, quantity = 200 } },
      }
      harness.ownedItems[SHOT_WRIT] = 1
      harness.completedQuests[SHOT_QUEST] = true
      OpenTab(5)

      FindRow(SHOT_WRIT):Click("RightButton")
      local menu = harness.contextMenus[#harness.contextMenus]
      assert.are.equal("Add to Shopping List", menu.entries[1].label)
      menu.entries[1].Pick()
      assert.are.equal(1, harness.ns.ShoppingList.GetCount(SHOT_WRIT))
      local request = harness.choiceRequests[#harness.choiceRequests]
      assert.are.same({ SHOT_WRIT, key, true }, { request.itemID, request.recipeKey, request.atBuyout })
      local materials = {}
      for _, row in ipairs(harness.ns.ShoppingList.GetMaterials().rows) do
        materials[row.itemID] = { row.need, row.have, row.toBuy }
      end
      assert.are.same({ [SHOT_WRIT] = { 1, 1, 0 }, [SHOT] = { 200, 0, 200 } }, materials)
    end)

    it("only prices the hand-in tab that is showing", function()
      setfenv(1, environment)
      OpenTab(5)
      local tabs = environment.ArbitrageWindow.Tabs
      assert.are.equal(2, harness.GetHandInPriceCalls("writ"))
      harness.ns.HandInPanel.Refresh()
      assert.are.equal(4, harness.GetHandInPriceCalls("writ"))
      assert.are.equal(0, harness.GetHandInPriceCalls("crate"), "doesn't price crates while Writs shows")

      tabs[4]:Click()
      harness.ns.HandInPanel.Refresh()
      assert.are.equal(8, harness.GetHandInPriceCalls("crate"))
      assert.are.equal(4, harness.GetHandInPriceCalls("writ"), "doesn't price writs while Crates shows")

      tabs[5]:Click()
      assert.are.equal(6, harness.GetHandInPriceCalls("writ"), "updates writ prices again when shown")
    end)
  end)
end)
