local NewEnvironment = dofile("tests/support/Environment.lua")

describe("ShoppingPurchase", function()
  local environment
  local ns, Fire, delayed, calls, chat, sounds, money, consumed, auctions, listed, searchStarts, changes, mailed

  local COPPER_ORE, BANDAGE_KIT, ODD_REAGENT = 30, 60, 61

  -- Runs the timers waiting this long.
  local function RunDelayed(seconds)
    local remaining = {}
    local due = {}
    for _, timer in ipairs(delayed) do
      if timer.seconds == seconds then
        due[#due + 1] = timer.callback
      else
        remaining[#remaining + 1] = timer
      end
    end
    delayed = remaining
    for _, callback in ipairs(due) do
      callback()
    end
  end

  local function Step()
    return (ns.ShoppingPurchase.GetStep())
  end

  before_each(function()
    environment = NewEnvironment()
    setfenv(1, environment)
    delayed, calls, chat, sounds, consumed, auctions, listed, searchStarts, mailed = {}, {}, {}, {}, {}, {}, {}, {}, {}
    money, changes = 100000, 0

    Fire = environment.FakeEventFrames()
    C_Timer = {
      After = function(seconds, callback)
        delayed[#delayed + 1] = { seconds = seconds, callback = callback }
      end,
    }
    function print(message)
      chat[#chat + 1] = message
    end
    function GetMoney()
      return money
    end
    function PlaySound(sound)
      sounds[#sounds + 1] = sound
    end
    SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 120 }
    C_Item = {
      GetItemInfo = function(itemID)
        if itemID == COPPER_ORE then
          return "Copper Ore", "[Copper Ore]"
        end
      end,
    }
    C_CurrencyInfo = {
      GetCoinTextureString = function(copper)
        return copper .. "c"
      end,
    }
    C_AuctionHouse = {
      StartCommoditiesPurchase = function(itemID, quantity)
        calls[#calls + 1] = { "start", itemID, quantity }
      end,
      ConfirmCommoditiesPurchase = function(itemID, quantity)
        calls[#calls + 1] = { "confirm", itemID, quantity }
      end,
      CancelCommoditiesPurchase = function()
        calls[#calls + 1] = { "cancel" }
      end,
      GetQuoteDurationRemaining = function()
        return 25
      end,
      PlaceBid = function(auctionID, bid)
        calls[#calls + 1] = { "bid", auctionID, bid }
      end,
      -- What the Auction House lists of what isn't a commodity, as it updates after each purchase.
      MakeItemKey = function(itemID)
        return { itemID = itemID }
      end,
      GetNumItemSearchResults = function(itemKey)
        return #(listed[itemKey.itemID] or {})
      end,
      GetItemSearchResultInfo = function(itemKey, index)
        return listed[itemKey.itemID][index]
      end,
    }
    ns = {
      ShoppingList = {
        RecordPurchase = function(itemID, quantity)
          mailed[#mailed + 1] = { itemID, quantity }
        end,
      },
      ShoppingSearch = {
        Consume = function(itemID, quantity)
          consumed[#consumed + 1] = { itemID, quantity }
        end,
        Start = function(requests, onFinished)
          searchStarts[#searchStarts + 1] = { requests = requests, onFinished = onFinished }
          return true
        end,
        GetAuctions = function(itemID)
          return auctions[itemID]
        end,
      },
      -- The shopping list refreshes as buying changes.
      ShoppingPanel = {
        Refresh = function()
          changes = changes + 1
        end,
      },
    }
    assert(loadfile("src/Terminology.lua"), "loads Terminology.lua")("Arbitrage", ns)
    assert(loadfile("src/ShoppingPurchase.lua"), "loads ShoppingPurchase.lua")("Arbitrage", ns)
    ns.ShoppingPurchase.Register()
  end)

  describe("a commodity", function()
    it("buys at once when the quote costs no more than the list showed", function()
      setfenv(1, environment)
      assert.is_true(ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210))
      assert.are.same({ { "start", COPPER_ORE, 8 } }, calls)
      assert.are.equal("quoting", Step())
      assert.is_false(ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210), "buys one thing at a time")

      Fire("COMMODITY_PRICE_UPDATED", 26, 210)
      assert.are.same({ "confirm", COPPER_ORE, 8 }, calls[2])
      assert.are.equal("buying", Step())

      Fire("COMMODITY_PURCHASE_SUCCEEDED")
      assert.are.equal("idle", Step())
      assert.are.same({ 120 }, sounds)
      assert.are.same({ { COPPER_ORE, 8 } }, consumed)
      assert.are.same({ { COPPER_ORE, 8 } }, mailed, "counts what's on its way by mail")
      assert.are.same({}, chat)
      -- Asking, the quote, and the purchase.
      assert.are.equal(3, changes)
    end)

    it("waits for you to accept a higher price, until the quote runs out", function()
      setfenv(1, environment)
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UPDATED", 27, 214)
      local step, purchase = ns.ShoppingPurchase.GetStep()
      assert.are.equal("confirm", step)
      assert.are.same({ itemID = COPPER_ORE, quantity = 8, expected = 210, total = 214 }, purchase)
      assert.are.equal(1, #calls, "doesn't buy without asking")

      ns.ShoppingPurchase.ConfirmAnyway()
      assert.are.same({ "confirm", COPPER_ORE, 8 }, calls[2])
      assert.are.equal("buying", Step())

      -- Without a price from the list, any quote asks first.
      Fire("COMMODITY_PURCHASE_SUCCEEDED")
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 2, nil)
      Fire("COMMODITY_PRICE_UPDATED", 20, 40)
      assert.are.equal("confirm", Step())
      RunDelayed(25)
      assert.are.equal("idle", Step(), "lets the quote go when it expires")
      assert.are.same({ "cancel" }, calls[#calls])
    end)

    it("won't buy what you can't afford", function()
      setfenv(1, environment)
      money = 200
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UPDATED", 26, 210)
      assert.are.equal("idle", Step())
      assert.are.same({ "cancel" }, calls[2])
      assert.are.same({ "|cff00ccffArbitrage:|r Not enough gold for 8x [Copper Ore] (210c)." }, chat)
    end)

    it("says why a Self-Found character can't buy", function()
      setfenv(1, environment)
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND")
      assert.are.equal("idle", Step())
      assert.are.same({
        "|cff00ccffArbitrage:|r Couldn't buy 8x [Copper Ore]: Self-Found characters can't use the Auction House.",
      }, chat)
    end)

    it("buys on a client without the Self-Found event", function()
      setfenv(1, environment)
      Fire = environment.FakeEventFrames("COMMODITY_PRICE_UNAVAILABLE_SELF_FOUND")
      assert(loadfile("src/ShoppingPurchase.lua"), "loads ShoppingPurchase.lua")("Arbitrage", ns)
      ns.ShoppingPurchase.Register()
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UPDATED", 26, 210)
      Fire("COMMODITY_PURCHASE_SUCCEEDED")
      assert.are.same({ { COPPER_ORE, 8 } }, mailed)
    end)

    it("says in chat when the listings are gone, the purchase fails, or the Auction House is silent", function()
      setfenv(1, environment)
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UNAVAILABLE")
      assert.are.equal("idle", Step())

      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UPDATED", 26, 210)
      Fire("COMMODITY_PURCHASE_FAILED")
      assert.are.equal("idle", Step())
      assert.are.same({}, consumed)
      assert.are.same({}, mailed)

      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      RunDelayed(10)
      assert.are.equal("idle", Step())
      assert.are.same({ "cancel" }, calls[#calls])
      assert.are.same({
        "|cff00ccffArbitrage:|r Couldn't buy 8x [Copper Ore]: not enough are listed any more.",
        "|cff00ccffArbitrage:|r Couldn't buy 8x [Copper Ore]: the Auction House refused it.",
        "|cff00ccffArbitrage:|r Couldn't buy 8x [Copper Ore]: the Auction House didn't answer.",
      }, chat)
      -- The earlier purchases' timers find nothing to give up on.
      RunDelayed(10)
      assert.are.equal(3, #chat)
    end)

    it("lets go of a purchase you cancel or leave the Auction House on", function()
      setfenv(1, environment)
      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("COMMODITY_PRICE_UPDATED", 27, 214)
      ns.ShoppingPurchase.Cancel()
      assert.are.equal("idle", Step())
      assert.are.same({ "cancel" }, calls[#calls])

      ns.ShoppingPurchase.BuyCommodity(COPPER_ORE, 8, 210)
      Fire("AUCTION_HOUSE_CLOSED")
      assert.are.equal("idle", Step())
      assert.are.same({ "cancel" }, calls[#calls])
      Fire("COMMODITY_PRICE_UPDATED", 26, 210)
      assert.are.equal("idle", Step(), "ignores a quote for a purchase it let go")
    end)
  end)

  describe("auctions", function()
    -- Two Bandage Kits at 50c each and two at 60c; three Odd Reagents at 30c.
    before_each(function()
      setfenv(1, environment)
      auctions[BANDAGE_KIT] = {
        { auctionID = 1, quantity = 2, unitPrice = 50 },
        { auctionID = 2, quantity = 2, unitPrice = 60 },
      }
      auctions[ODD_REAGENT] = { { auctionID = 4, quantity = 3, unitPrice = 30 } }
    end)

    local function ReviewAndAccept(requests)
      local planned
      assert.is_true(ns.ShoppingPurchase.Review(requests, function(plan)
        planned = plan
      end))
      assert.are.equal("reviewing", Step())
      searchStarts[#searchStarts].onFinished()
      assert.are.equal("idle", Step())
      return planned
    end

    it("plans the cheapest auctions, one item each, for each need, saying what isn't listed", function()
      setfenv(1, environment)
      local requests = {
        { itemID = BANDAGE_KIT, quantity = 3 },
        { itemID = ODD_REAGENT, quantity = 5 },
      }
      local plan = ReviewAndAccept(requests)
      assert.are.equal(requests, searchStarts[1].requests, "searches them first")
      assert.are.same({
        auctions = {
          { itemID = BANDAGE_KIT, auctionID = 1, buyout = 50 },
          { itemID = BANDAGE_KIT, buyout = 50 },
          { itemID = BANDAGE_KIT, auctionID = 2, buyout = 60 },
          { itemID = ODD_REAGENT, auctionID = 4, buyout = 30 },
          { itemID = ODD_REAGENT, buyout = 30 },
          { itemID = ODD_REAGENT, buyout = 30 },
        },
        index = 1,
        total = 250,
        short = { [ODD_REAGENT] = 2 },
      }, plan)
      assert.are.same({}, calls, "buys nothing until accepted")
    end)

    it("buys one auction a click once accepted, starting from the click that accepted", function()
      setfenv(1, environment)
      local plan = ReviewAndAccept({ { itemID = BANDAGE_KIT, quantity = 3 } })
      ns.ShoppingPurchase.StartAuctions(plan)
      assert.are.same({ { "bid", 1, 50 } }, calls)
      assert.are.equal("bidding", Step())

      Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 99)
      assert.are.equal("bidding", Step(), "waits for its own auction")
      Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      local step, _, current = ns.ShoppingPurchase.GetStep()
      assert.are.same({ "auctions", 2 }, { step, current.index })
      assert.are.same({ { BANDAGE_KIT, 1 } }, consumed)
      assert.are.same({ { BANDAGE_KIT, 1 } }, mailed)
      assert.are.same({ 120 }, sounds)

      -- The row lists its next at 50c under a new ID, and the one bought for a moment longer.
      listed[BANDAGE_KIT] = {
        { auctionID = 1, buyoutAmount = 50, containsOwnerItem = false },
        { auctionID = 6, buyoutAmount = 50, containsOwnerItem = true },
        { auctionID = 5, buyoutAmount = 50, containsOwnerItem = false },
      }
      ns.ShoppingPurchase.BuyNextAuction()
      assert.are.same({ "bid", 5, 50 }, calls[2])
      Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 5)
      ns.ShoppingPurchase.BuyNextAuction()
      assert.are.same({ "bid", 2, 60 }, calls[3], "buys the next row's first by the ID it was found with")
      Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 2)
      assert.are.same({ "idle" }, { ns.ShoppingPurchase.GetStep() }, "finishes after the last")
    end)

    it("doesn't tell a Self-Found character to pick again", function()
      setfenv(1, environment)
      ns.ShoppingPurchase.StartAuctions(ReviewAndAccept({ { itemID = BANDAGE_KIT, quantity = 3 } }))
      Fire("AUCTION_HOUSE_SHOW_ERROR", 27)
      assert.are.same({ "idle" }, { ns.ShoppingPurchase.GetStep() })
      assert.are.same({
        "|cff00ccffArbitrage:|r Couldn't buy 1x item 60: Self-Found characters can't use the Auction House.",
      }, chat)
    end)

    it("stops when an auction is gone, can't be afforded, or you stop it", function()
      setfenv(1, environment)
      local requests = { { itemID = BANDAGE_KIT, quantity = 3 } }
      ns.ShoppingPurchase.StartAuctions(ReviewAndAccept(requests))
      Fire("AUCTION_HOUSE_SHOW_ERROR", 4)
      assert.are.same({ "idle" }, { ns.ShoppingPurchase.GetStep() })
      assert.are.equal(
        "|cff00ccffArbitrage:|r Couldn't buy 1x item 60: it's no longer listed. Review the auctions to pick again.",
        chat[1]
      )

      money = 40
      ns.ShoppingPurchase.StartAuctions(ReviewAndAccept(requests))
      assert.are.equal("idle", Step())
      assert.are.equal("|cff00ccffArbitrage:|r Not enough gold for 1x item 60 (50c).", chat[2])

      money = 100000
      ns.ShoppingPurchase.StartAuctions(ReviewAndAccept(requests))
      Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      ns.ShoppingPurchase.BuyNextAuction()
      assert.are.equal("idle", Step())
      assert.are.equal(
        "|cff00ccffArbitrage:|r Couldn't buy 1x item 60: none are listed at 50c any more. Review the auctions to pick again.",
        chat[3]
      )

      ns.ShoppingPurchase.StartAuctions(ReviewAndAccept(requests))
      Fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 1)
      ns.ShoppingPurchase.Cancel()
      assert.are.same({ "idle" }, { ns.ShoppingPurchase.GetStep() })
    end)
  end)
end)
