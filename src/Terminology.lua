local _, ns = ...

-- A chat message, after the addon's name. Here, in the first file loaded, so every file can use it.
---@param message string
function ns.Print(message)
  print("|cff00ccffArbitrage:|r " .. message)
end

-- The labels and definitions for the terms used across Arbitrage.
ns.Terminology = {}

---@class ArbitrageTerm
---@field label string what players see as the name
---@field definition string a full sentence explaining it

---@type ArbitrageTerm
ns.Terminology.vendor = {
  label = "Vendor",
  definition = "What a vendor pays for each unit of the item.",
}

---@type ArbitrageTerm
ns.Terminology.typicalDisenchant = {
  label = "Typical Disenchant",
  definition = "What disenchanting one item is expected to bring at Typical prices, selling its materials at the Auction House after the 5% cut, or to a vendor when that pays more. Needs Disenchant Buddy and a character on the realm with Enchanting.",
}

---@type ArbitrageTerm
ns.Terminology.currentDisenchant = {
  label = "Current Disenchant",
  definition = "What disenchanting one item is expected to bring at Current prices, selling its materials at the Auction House after the 5% cut, or to a vendor when that pays more. Needs Disenchant Buddy and a character on the realm with Enchanting.",
}

-- The short tags for how a craft sells, beside its name and its profits.
---@type table<ArbitrageSaleMethod, string>
ns.Terminology.saleMethods = { auction = "AH", vendor = "Vendor", disenchant = "DE" }

---@type ArbitrageTerm
ns.Terminology.typical = {
  label = "Typical",
  definition = "The item's usual price over the last 14 days.",
}

---@type ArbitrageTerm
ns.Terminology.current = {
  label = "Current",
  definition = "The item's cheapest listing price in the latest scan.",
}

---@type ArbitrageTerm
ns.Terminology.typicalCraftCost = {
  label = "Typical Craft Cost",
  definition = "Cheapest way to make one item at Typical prices, including vendors and intermediate crafts.",
}

---@type ArbitrageTerm
ns.Terminology.currentCraftCost = {
  label = "Current Craft Cost",
  definition = "Cheapest way to make one item at Current prices, including vendors and intermediate crafts.",
}

---@type ArbitrageTerm
ns.Terminology.typicalProfit = {
  label = "Typical Profit",
  definition = "Profit from crafting and selling an item at Typical prices, or to a vendor or by disenchanting it when that pays more. Accounts for the 5% Auction House cut.",
}

---@type ArbitrageTerm
ns.Terminology.currentProfit = {
  label = "Current Profit",
  definition = "Profit from crafting and selling an item at Current prices, or to a vendor or by disenchanting it when that pays more. Accounts for the 5% Auction House cut.",
}

---@type ArbitrageTerm
ns.Terminology.typicalRoi = {
  label = "Typical ROI",
  definition = "Return on investment at Typical prices: Typical Profit as a share of Typical Craft Cost. At +100%, a sale brings in twice what crafting it cost.",
}

---@type ArbitrageTerm
ns.Terminology.currentRoi = {
  label = "Current ROI",
  definition = "Return on investment at Current prices: Current Profit as a share of Current Craft Cost.",
}

---@type ArbitrageTerm
ns.Terminology.crateFavor = {
  label = "Favor",
  definition = "The Merchant's Favor handing in the filled crate pays. It also pays 50 copper for each Favor.",
}

---@type ArbitrageTerm
ns.Terminology.crateBundle = {
  label = "Fill With",
  definition = "The bundle that fills the crate for least at Current prices. Its material is made rather than bought when a recipe your characters know makes it for less.",
}

---@type ArbitrageTerm
ns.Terminology.cratePrice = {
  label = "Crate",
  definition = "The empty crate's Current price.",
}

---@type ArbitrageTerm
ns.Terminology.currentFillPerFavor = {
  label = "Fill / Favor",
  definition = "What filling a crate you already have costs for each Merchant's Favor at Current prices, less the coin handing it in pays. Below zero when the coin pays for the whole bundle.",
}

---@type ArbitrageTerm
ns.Terminology.currentBuyAndFillPerFavor = {
  label = "Buy + Fill / Favor",
  definition = "What buying the crate and filling it costs for each Merchant's Favor at Current prices, less the coin handing it in pays.",
}

---@type ArbitrageTerm
ns.Terminology.waylaidCrates = {
  label = "Waylaid Crates",
  definition = "Costs are for each Merchant's Favor, less the coin handing a crate in pays. "
    .. "Right-click a crate to add it to your shopping list.",
}

---@type ArbitrageTerm
ns.Terminology.writReputation = {
  label = "Rep",
  definition = "The reputation handing in the writ pays your supply faction: 75 for a Journeyman writ, 125 for an Expert one, 200 for an Artisan one. Their Coin Pouches pay about 35s, 75s, and 1g 50s on average, respectively.",
}

---@type ArbitrageTerm
ns.Terminology.writRequest = {
  label = "Fill With",
  definition = "What the writ asks for, made rather than bought when a recipe your characters know makes it for less.",
}

---@type ArbitrageTerm
ns.Terminology.writPrice = {
  label = "Writ",
  definition = "The writ's Current price.",
}

---@type ArbitrageTerm
ns.Terminology.currentFillPerReputation = {
  label = "Fill / Rep",
  definition = "What filling a writ you already have costs for each reputation at Current prices, less the Coin Pouch's average coin. Below zero when the pouch pays for it all.",
}

---@type ArbitrageTerm
ns.Terminology.currentBuyAndFillPerReputation = {
  label = "Buy + Fill / Rep",
  definition = "What buying the writ and filling it costs for each reputation at Current prices, less the Coin Pouch's average coin.",
}

---@type ArbitrageTerm
ns.Terminology.craftsmansWrits = {
  label = "Craftsman's Writs",
  definition = "Costs are for each reputation, less a Coin Pouch's average coin. Right-click a writ to add it to your shopping list.",
}
