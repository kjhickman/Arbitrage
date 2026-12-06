local NewEnvironment = dofile("tests/support/Environment.lua")

describe("CratePanel", function()
  -- Apprentice Ingots and Apprentice Fabrics pay 10 Favor; Apprentice Ore and Curiosities pay 5.
  local INGOTS, FABRICS, ORE, CURIOSITIES = 248703, 248702, 248683, 248685
  local BRONZE_BAR, CURED_LIGHT_HIDE, COPPER_ORE = 2841, 4231, 2770
  local environment
  local harness
  local content
  local components

  -- A price as WaylaidCrates.Price gives one, for a bundle bought outright at unitPrice each.
  local function Filled(crateID, favor, materialID, quantity, unitPrice, cratePrice, reasons)
    local cost = quantity * unitPrice
    return {
      fill = {
        recipeKey = ("waylaid:%d:%d"):format(crateID, materialID),
        cost = cost,
        reasons = reasons or {},
        isUncertain = reasons ~= nil,
        leaves = { [materialID] = { itemID = materialID, quantity = quantity, price = unitPrice, source = "auction" } },
      },
      bundle = { itemID = materialID, quantity = quantity },
      crate = cratePrice,
      fillPerFavor = cost / favor - 50,
      buyAndFillPerFavor = cratePrice and (cratePrice + cost) / favor - 50,
      isUncertain = reasons ~= nil,
      reasons = reasons or {},
    }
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
    harness.crates[itemID] = {
      favor = favor,
      coin = favor * 50,
      current = current,
      typical = typical or Unpriced(),
    }
  end

  local function OpenCratesTab()
    harness.ns.Window.Toggle()
    environment.ArbitrageWindow.Tabs[4]:Click()
    content = harness.GetWindowContents()[4]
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
    for _, key in ipairs({ "favor", "bundle", "crate", "fillPerFavor", "buyAndFillPerFavor" }) do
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

    AddCrate(INGOTS, "Apprentice Ingots", 10, Filled(INGOTS, 10, BRONZE_BAR, 10, 150, 1500))
    -- The coin handing it in pays covers its bundle.
    AddCrate(FABRICS, "Apprentice Fabrics", 10, Filled(FABRICS, 10, CURED_LIGHT_HIDE, 2, 100, 5000))
    -- Nothing that fills it is listed now, so it fills at Typical prices.
    AddCrate(ORE, "Apprentice Ore", 5, Unpriced(), Filled(ORE, 5, COPPER_ORE, 20, 30, 100, { "prices swing a lot" }))
    AddCrate(CURIOSITIES, "Apprentice Curiosities", 5, Unpriced())
  end)

  it("lists every crate, cheapest to buy and fill for each Favor first", function()
    setfenv(1, environment)
    OpenCratesTab()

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

    -- Costs sort cheapest first when their header is clicked.
    components.headers["Fill / Favor"]:Click()
    assert.are.same(
      { "Apprentice Fabrics", "Apprentice Ingots", "Apprentice Ore", "Apprentice Curiosities" },
      VisibleNames()
    )
  end)

  it("prices crates only while the tab can be seen", function()
    setfenv(1, environment)
    harness.ns.Window.Toggle()
    assert.are.equal(0, harness.GetCratePriceCalls())

    environment.ArbitrageWindow.Tabs[4]:Click()
    assert.are.equal(4, harness.GetCratePriceCalls())
    harness.ns.CratePanel.Refresh()
    assert.are.equal(8, harness.GetCratePriceCalls(), "prices change while it shows")

    environment.ArbitrageWindow.Tabs[1]:Click()
    harness.ns.CratePanel.Refresh()
    assert.are.equal(8, harness.GetCratePriceCalls())
    environment.ArbitrageWindow.Tabs[4]:Click()
    assert.are.equal(12, harness.GetCratePriceCalls(), "catches up as it shows")
  end)

  it("adds filling a crate with its cheapest bundle to the shopping list from its menu", function()
    setfenv(1, environment)
    for key, crateID, materialID, quantity in
      ([[waylaid:248703:2841 248703 2841 10 waylaid:248683:2770 248683 2770 20]]):gmatch("(%S+) (%d+) (%d+) (%d+)")
    do
      harness.crateFillRecipes[key] = {
        recipeKey = key,
        outputItemID = tonumber(crateID),
        outputQuantity = 1,
        reagents = {
          { itemID = tonumber(crateID), quantity = 1 },
          { itemID = tonumber(materialID), quantity = tonumber(quantity) },
        },
      }
    end
    OpenCratesTab()

    FindRow(INGOTS):Click("RightButton")
    local menu = harness.contextMenus[#harness.contextMenus]
    assert.are.equal("Add to Shopping List", menu.entries[1].label)
    menu.entries[1].Pick()
    assert.are.equal(1, harness.ns.ShoppingList.GetCount(INGOTS))
    assert.are.equal("waylaid:248703:2841", harness.ns.ShoppingList.GetCrafts()[1].recipeKey)
    local request = harness.choiceRequests[#harness.choiceRequests]
    assert.are.same({ INGOTS, "waylaid:248703:2841", true }, { request.itemID, request.recipeKey, request.atBuyout })

    -- Its materials are the empty crate and the bundle.
    local materials = {}
    for _, row in ipairs(harness.ns.ShoppingList.GetMaterials().rows) do
      materials[#materials + 1] = row.name .. " x" .. row.need
    end
    assert.are.same({ "Bronze Bar x10", "Waylaid Crate: Apprentice Ingots x1" }, materials)

    -- A crate filled at Typical prices makes its choices at them.
    FindRow(ORE):Click("RightButton")
    harness.contextMenus[#harness.contextMenus].entries[1].Pick()
    request = harness.choiceRequests[#harness.choiceRequests]
    assert.are.same({ ORE, "waylaid:248683:2770", false }, { request.itemID, request.recipeKey, request.atBuyout })

    -- With no bundle priced, there's nothing to fill it with.
    FindRow(CURIOSITIES):Click("RightButton")
    menu = harness.contextMenus[#harness.contextMenus]
    assert.is_false(menu.entries[1]:IsEnabled())
    menu.entries[1].Pick()
    assert.are.equal(0, harness.ns.ShoppingList.GetCount(CURIOSITIES))
  end)

  it("shows what handing a crate in pays and what filling it takes", function()
    setfenv(1, environment)
    OpenCratesTab()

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

  it("names a bundle's material once the game loads it", function()
    setfenv(1, environment)
    local bronze = harness.itemInfo[BRONZE_BAR]
    harness.itemInfo[BRONZE_BAR] = nil
    OpenCratesTab()
    assert.are.equal("10 Item #2841", FindRow(INGOTS).bundle.text)
    assert.is_true(Contains(harness.requestedItemIDs, BRONZE_BAR))

    harness.itemInfo[BRONZE_BAR] = bronze
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", BRONZE_BAR, true)
    harness.RunAllTimers()
    assert.are.equal("10 Bronze Bar", FindRow(INGOTS).bundle.text)

    -- Hidden, the tab stops listening, and names what loaded as it shows again.
    environment.ArbitrageWindow.Tabs[1]:Click()
    harness.FireEvent("GET_ITEM_INFO_RECEIVED", BRONZE_BAR, true)
    assert.are.equal(0, #harness.timers)
  end)
end)
