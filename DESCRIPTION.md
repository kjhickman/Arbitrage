# Arbitrage

Find out which of your crafts make gold on World of Warcraft: Forever, and how much.

Arbitrage scans the Auction House and ranks every recipe your characters know by profit, after the Auction House cut.

- One list covers all your characters on the realm. It shows who can make each craft and whether to sell it to the Auction House or a vendor.
- Craft costs follow the whole recipe tree. For each material, Arbitrage buys it, uses a vendor, or crafts it, whichever is cheapest. Materials made on a cooldown, such as Mooncloth, count at the price to buy them.
- Each craft shows two profits: Typical Profit, at the usual price over the last 14 days, and Current Profit, at the cheapest listings in your latest scan. Estimates based on thin data are marked in yellow.
- With Disenchant Buddy 2.10.0 or later and a character with Enchanting, a craft can also sell by disenchanting it. When its materials are worth more than the item itself, its profits count them, and item tooltips show what disenchanting any item is worth.
- Profits appear beside each recipe in your profession window, prices appear on item tooltips, and a searchable database holds every item you've priced.
- Click any craft or database item to chart its price over the last 14 days next to its full pricing details.
- The shopping list takes crafts from Opportunities, or any item from the Database or the Auction House, and shows every material they need, what you already have, and what's left to buy.
- Opportunities can also list the crafts no character knows yet, priced the same way as the ones they do.

## Arbitrage Companion

Arbitrage Companion is an optional desktop app that keeps your prices fresh. Download it for
[Windows](https://arbitrage-wow.fyi/v1/companion/latest/windows-x86_64) or
[macOS (Apple silicon)](https://arbitrage-wow.fyi/v1/companion/latest/macos-aarch64).

- Fills in Typical and Current prices, random-enchant gear included, from Blizzard's hourly Auction House data.
- Adds each item's region-wide Sale Rate and Average Sale Price from TradeSkillMaster's public Forever data.
- Runs in the tray and syncs once an hour, plus whenever the game saves. Your own scans still count when they're newer than the synced prices.

Sign in with Battle.net. The Companion syncs prices for the realms and factions you've played in the last week, and that list is all it uploads. The game reads synced prices at login, so they appear the next time you log in or `/reload`.

## Getting started

1. On each character, open each profession's window once so Arbitrage learns its recipes.
2. At your faction's Auction House, open the **Arbitrage** tab and click **Full Scan** at the bottom right.
3. Check your opportunities there, or anywhere with `/arb`.

After updating Arbitrage, open each profession window again so it records skill-up chances. Opportunities uses WoW's profession skill-up icons to show the best chance among the listed crafters. Hover a craft to see who can gain skill and how many points per craft, based on each crafter's last profession window update.
To hide the icons but keep the hover details, uncheck **Show Skill-Up Icons** under **Opportunities** in `/arb settings`.

To see what's worth learning, choose **Recipes → Unlearned (Experimental)** or **All** in the Opportunities filter. Unlearned crafts are recipes that your characters' profession windows list but none of them knows, and a lock marks each one. Hover one to see who could learn it. Profession windows also list recipes nobody can learn, so Arbitrage shows an unlearned craft only when its item has an Auction House price. Add one to the Shopping List to see what making it takes before you learn it.

If you use What's Training, its tab in the professions window shows each recipe's profit beside its name, following the crafting window's settings, with its costs on hover.

If you use Disenchant Buddy, log in once on each character with Enchanting so Arbitrage knows who can disenchant. Opportunities tags crafts worth more disenchanted DE, and **Sell to → Disenchant** in the filter menu shows only them. To hide either tooltip line, uncheck **Show Current Disenchant** or **Show Typical Disenchant** under **Item Tooltips** in `/arb settings`.

Arbitrage works with your faction's Auction House only. Neutral Auction Houses, such as Booty Bay's, keep their own prices and take a larger cut, so Arbitrage doesn't scan or price them.

**Quick Scan** refreshes Current prices (the cheapest listings) and works even while Full Scan is on cooldown. Full Scan also updates Typical prices and the Current prices of random-enchant gear.

Your frame rate drops a little during a Full Scan while Arbitrage reads and prices the auctions. To trade frame rate for speed, change **Scan Work Per Frame** under **Scans** in `/arb settings`: higher finishes sooner, lower keeps the game smoother.

If you use Auctionator, its default summary scan also refreshes Arbitrage's Current prices, and its slower alternate scan updates Typical prices too. Wait for Arbitrage's chat message before closing the Auction House.

## Commands

- `/arb`: toggle the Arbitrage window
- `/arb settings`: open the settings
- `/arb forget <character>`: remove a character's recipes (needed after deleting a character)
- `/arb help`: list commands

The minimap's Addon Compartment menu also opens the window. For a separate minimap button, check **Show Minimap Button** under **Minimap** in `/arb settings`. Left-click it to open the window, or right-click it for settings.
