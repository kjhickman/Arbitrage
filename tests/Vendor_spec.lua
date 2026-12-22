local NewEnvironment = dofile("tests/support/Environment.lua")

describe("Vendor", function()
  local environment
  local ns
  local events
  local onEvent
  local prices
  local opportunityRefreshes
  local handInRefreshes
  local databaseInvalidations
  local offers

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    events = {}
    onEvent = nil
    prices = {}
    opportunityRefreshes = 0
    handInRefreshes = 0
    databaseInvalidations = 0

    function CreateFrame()
      return {
        RegisterEvent = function(_, eventName)
          events[eventName] = true
        end,
        SetScript = function(_, _, callback)
          onEvent = callback
        end,
      }
    end

    offers = {
      {
        itemID = 100,
        info = { price = 25, stackCount = 5, numAvailable = -1, isPurchasable = true, hasExtendedCost = false },
      },
      {
        itemID = 100,
        info = { price = 5, stackCount = 1, numAvailable = 1, isPurchasable = true, hasExtendedCost = false },
      },
      {
        itemID = 200,
        info = { price = 10, stackCount = 1, numAvailable = -1, isPurchasable = true, hasExtendedCost = true },
      },
      {
        itemID = 300,
        info = { price = 0, stackCount = 1, numAvailable = -1, isPurchasable = true, hasExtendedCost = false },
      },
      {
        itemID = 400,
        info = { price = 10, stackCount = 1, numAvailable = -1, isPurchasable = false, hasExtendedCost = false },
      },
      {
        itemID = 500,
        info = { price = 10, stackCount = 200, numAvailable = -1, isPurchasable = true, hasExtendedCost = false },
      },
    }

    function GetMerchantNumItems()
      return #offers
    end

    function GetMerchantItemID(index)
      return offers[index].itemID
    end

    C_MerchantFrame = {
      GetItemInfo = function(index)
        return offers[index].info
      end,
    }

    local sellPrices = { [100] = 3, [200] = 0 }
    C_Item = {
      GetItemInfo = function(itemID)
        return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, sellPrices[itemID]
      end,
    }

    ns = {
      Database = {
        RecordVendorPrice = function(itemID, price)
          local before = prices[itemID]
          prices[itemID] = math.min(before or price, price)
          return prices[itemID] ~= before
        end,
      },
      OpportunityPanel = {
        Refresh = function()
          opportunityRefreshes = opportunityRefreshes + 1
        end,
      },
      HandInPanel = {
        Refresh = function()
          handInRefreshes = handInRefreshes + 1
        end,
      },
      DatabaseIndex = {
        InvalidateCrafts = function()
          databaseInvalidations = databaseInvalidations + 1
        end,
      },
    }
    assert(loadfile("src/Vendor.lua"), "loads Vendor.lua")("Arbitrage", ns)
  end)

  it("reads per-item sell prices while preserving zero and unknown values", function()
    setfenv(1, environment)
    assert(ns.Vendor.GetSellPrice(100) == 3, "reads the per-item vendor sell price rather than the purchase price")
    assert(ns.Vendor.GetSellPrice(200) == 0, "preserves zero for items that cannot be sold")
    assert(ns.Vendor.GetSellPrice(300) == nil, "leaves uncached sell prices unknown")
  end)

  it("registers merchant refresh events", function()
    setfenv(1, environment)
    ns.Vendor.Register()
    assert(events.MERCHANT_SHOW and events.MERCHANT_UPDATE, "registers merchant refresh events")
  end)

  it("normalizes batch prices to whole copper per unit", function()
    setfenv(1, environment)
    ns.Vendor.Register()
    onEvent()
    assert(prices[100] == 5, "converts a vendor batch to its per-unit price")
    assert(prices[500] == 1, "rounds a sub-copper per-unit price up to whole copper")
  end)

  it("ignores extended-cost, free, and unpurchasable offers", function()
    setfenv(1, environment)
    ns.Vendor.Register()
    onEvent()
    assert(prices[200] == nil, "ignores extended-cost offers")
    assert(prices[300] == nil, "ignores free offers")
    assert(prices[400] == nil, "ignores unpurchasable offers")
    assert.are.equal(1, opportunityRefreshes)
    assert.are.equal(1, handInRefreshes)
    assert.are.equal(1, databaseInvalidations)
  end)

  it("refreshes again only when a price drops", function()
    setfenv(1, environment)
    ns.Vendor.Register()
    onEvent()
    onEvent()
    assert.are.same({ 1, 1, 1 }, { opportunityRefreshes, handInRefreshes, databaseInvalidations })

    offers[1].info.price = 20
    onEvent()
    assert.are.same({ 2, 2, 2 }, { opportunityRefreshes, handInRefreshes, databaseInvalidations })
  end)

  it("skips refreshing opportunities when a merchant has no qualifying offers", function()
    setfenv(1, environment)
    offers = {
      {
        itemID = 200,
        info = { price = 10, stackCount = 1, numAvailable = -1, isPurchasable = true, hasExtendedCost = true },
      },
    }
    ns.Vendor.Register()
    onEvent()
    assert.are.equal(0, opportunityRefreshes)
    assert.are.equal(0, handInRefreshes)
    assert.are.equal(0, databaseInvalidations)
  end)
end)
