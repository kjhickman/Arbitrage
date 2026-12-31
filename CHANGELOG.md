# Changelog

## Unreleased

### Addon

- Open the Database tab right away after a vendor or profession window, instead of reading every price again.
- Stop reading prices for the Database tab while it's closed, and pick up where it left off when you return.
- Read prices for the Database tab in about 15% less time.
- Stop the Database tab from freezing for a moment as its rows appear.
- Price materials made on a cooldown, such as Mooncloth and Arcanite Bars, at what they cost to buy instead of what they cost to make.

## v1.0.2

### Addon

- Support WoW: Forever 1.60.2.
- Say why when a Self-Found character can't buy from the Auction House.

### Companion

- Keep synced prices loading on WoW: Forever 1.60.2. Update the Companion before the patch.

## v1.0.1

### Addon

- Update Craftsman's Writs for the December 8 hotfix. Writs pay more reputation and coin, and each character can hand in each writ once.

## v1.0.0

### Addon

- Add a Shopping List tab in the Auction House and `/arb` to queue crafts or any item, sum materials after bags, bank, and mail, and hide items you already have.
- Choose whether to craft or buy each craftable material on the Shopping List, refresh live Auction House prices across all list materials (excluding your own auctions), and automatically pick the cheaper option.
- Buy Shopping List materials directly in the Auction House, with one-click Review for single-item auctions.
- Rename Market Value to Typical and Buyout to Current across all prices, costs, and profits.
- Add Vendor price to item tooltips (toggleable with **Show Vendor** in `/arb settings`), align tooltip Typical Profit with Opportunities, and plot only daily Average Price on the price chart.
- Customize Opportunities and Database table columns (show, hide, reorder, and resize) with saved layouts and per-table sorts, and add optional Typical, Current, Typical ROI, and Current ROI columns to Opportunities.
- Split the Opportunities minimum profit filter into Current and Typical (both defaulting to all crafts), and rename the combined Sell to option to Any.
- Add Minimum ROI, Minimum sale rate, and Skill-up filters to Opportunities, and show skill-up icons for the current character only (hover for all crafters).
- Add a **Recipes** filter in Opportunities (`Known`, `Unlearned (Experimental)`, `All`) to price unlearned recipes after opening each profession window, add them to the Shopping List, and price unlearned-only items in tooltips.
- Show recipe profits beside recipe names in the What's Training tab.
- Price disenchant outcomes with Disenchant Buddy 2.10.0 or later, tagging crafts `DE` when disenchanting beats selling and adding **Typical Disenchant** and **Current Disenchant** columns, filter, and tooltip toggles. Log in once on each enchanter after updating so Arbitrage records Enchanting.
- Add **Crates** and **Writs** tabs in `/arb` ranking Waylaid Crates by cost per favor and Craftsman's Writs by cost per reputation (including Coin Pouch payouts and daily completions), with Shopping List fills.
- Read Blizzard's hourly Auction House snapshots (including random-enchant gear) from the updated Companion, using local scans only when newer, and keep local scans for 14 days instead of 30.

### Companion

- Sync Blizzard's hourly Auction House snapshots (14-day history, including random-enchant gear) and TradeSkillMaster region-wide sales instead of TSM realm data or user scans.
- Stop uploading user scans and vendor prices between PCs. Local scans still apply on the PC that made them.
- Sync hourly after new prices arrive, on game save, and within a minute of waking from sleep, skipping file rewrites when nothing changed.
- Requires the matching addon update to read the new synced price format.

### Worker

- Collect Blizzard's hourly Auction House snapshots for all realms and factions (including random-enchant gear) and TradeSkillMaster region-wide sales into R2.
- Serve up to 14 days of price history, latest prices, and region sales to updated Companions with per-account rate limiting, alongside the legacy sync format.

## v0.8.7

### Companion

- Add **Receive Beta Updates** (and **Return to Stable...**) in the tray settings to opt into beta builds.

### Worker

- Serve the Companion beta update feed separately from the stable channel.
- Fix HTTP 500 errors on a Companion's first sync of regional sales after updating to 0.8.6.

## v0.8.6

### Addon

- Cut memory usage across stored prices, Full Scans, and the Database tab, and speed up login with Companion prices, Quick Scans, item pricing, and Database sorting.
- Release cached Database tab rows when prices change while closed (reopening rebuilds them in a few seconds).
- Record Buyout and units listed on Full Scans and Quick Scans, and show daily Buyout and units listed on price charts, item details, and the Database **Listed** column.
- Show TradeSkillMaster region-wide sale rate and average sale price from the Companion in item details, tooltips, and the **Sale Rate** column (excluding random-enchant gear).
- List items seen only in Quick Scans or TSM Buyouts in the Database tab.
- First login after updating converts saved prices to the new format, drops old grey items, and clears prior Quick Scans.
- Adjust scan wait messages to match Full Scan and Quick Scan timings, and remove the 15-minute retry hint on Quick Scans.

### Companion

- Sync scan Buyouts, units listed, Quick Scans, and TSM region-wide sales, omitting known grey items.
- Requires updating the addon and Companion together for database version 3. The first sync re-downloads 30 days of prices.

### Worker

- Store scan Buyouts and units listed, keeping one Quick Scan and one Full Scan per hour.
- Serve TSM hourly Buyouts and region-wide sales, excluding random-enchant gear.

## v0.8.5

### Addon

- Click an item in Opportunities or Database to open an item details panel with a 14-day price chart, Market Value, Buyout, vendor price, and crafting breakdown.

### Companion

- Sync scans incrementally so large histories no longer hit size limits or HTTP 500 errors. Requires updating to keep syncing and re-downloads 30 days of prices once.
- Retry failed syncs every 5 minutes only on network or server errors, and fix duplicate "Sync failed" text in error messages.

### Worker

- Batch synced prices in roughly 2 MB chunks and expire TSM realm and region data after 30 days.

## v0.8.4

### Addon

- Speed up Full Scans (roughly 15s post-response instead of 38s at default settings) and price items whose data loads late instead of skipping them.
- Preserve random enchants on gear whose item link loads late during a Full Scan.
- Add **Scan Work Per Frame** (default 10 ms) under **Scans** in `/arb settings`, and update scan wait and cancel timings.
- Show the Database tab sooner by loading gear stats afterward, throttling live row updates, and remembering known grey items.
- Show only active filters above the Opportunities and Database tables without item counts.
- Fix Quick Scans in v0.8.3 skipping items not already loaded in memory, and exclude grey items from Arbitrage Quick Scans.

## v0.8.3

### Addon

- Ignore grey (Poor-quality) items in scans, pricing, and item tooltips.
- Simplify `/arb status` to stored data and recent scans.
- Add an optional minimap button, off by default, under **Show Minimap Button** in `/arb settings`.

### Companion

- Use the Arbitrage icon for Arbitrage Data in the in-game AddOns list.

## v0.8.2

### Addon

- Add **Quick Scan** (and read Auctionator summary scans) to refresh Buyouts without affecting Market Value or the full-scan cooldown, and remove scan buttons from the standalone window.
- Combine Opportunities into one table showing Market Value and Buyout craft costs and profits side by side, and simplify row tooltips.
- Show item Buyout and scan age on item tooltips (toggleable via **Show Buyout** in `/arb settings`), and unify Market Value, Buyout, Craft Cost, and Buyout Craft Cost naming.
- Show Buyout Profit in the profession window, and show craft costs and profit on recipe tooltips even before learning the recipe.
- Show skill-up icons per crafter in Opportunities, with chances on hover.
- Use the newest Buyout across Full Scans, Quick Scans, and Companion prices while keeping Full Scan Buyouts for random-enchant gear.
- Fall back to pricing gear by item ID when its item link fails to load during a Full Scan.
- List Arbitrage under Auctions in the AddOns settings list, and show expected wait times during scans.

### Companion

- Sync your latest Full Scan's Buyouts for random-enchant gear alongside newer TSM prices.

### Worker

- Poll TSM realm prices every 15 minutes, skipping unchanged feeds and honoring rate limits.

## v0.8.1

### Addon

- Add Opportunities price views (**Typical**, **Last Scan**, **Buy Now, Sell Later**), apply minimum profit to the active view, and update the glossary.
- Show estimated profit per craft for unlearned recipes at profession trainers.
- Fix Market Value rounding that could flicker crafting window profits by 1 copper.
- Warn when a full scan is slow and suggest retrying after a minute.

### Companion

- Rename **Launch at Login** to **Launch on Startup** and clarify the warning when updating the setting fails.

## v0.8.0

### Addon

- Add a standalone `/arb` window (also via the Addon Compartment menu) with **Opportunities** and **Database** tabs and `/arb help`.
- Add profession, crafter, and Sell to filters and search to Opportunities, and show per-item costs and profits across Opportunities and the crafting window.
- Add a **Database** tab listing all priced items with search, sorting, and filters (category, slot, rarity, stats, level, Market Value, craftability, last seen, and uncertainty).
- Color item names by rarity, hide copper above 1 gold, and support Shift-click chat linking and Ctrl-click dress-up in both tables.
- Price random-suffix gear separately per suffix.
- Drop neutral Auction House support.
- Replace vendor profit tooltip lines with optional **Show Craft Profit**, standardize **Craft Cost** and **Buyout Cost** naming, and clarify tooltip scan details.
- Give the crafting window its own minimum profit setting and show profit or loss on hover for crafts below it.
- Dim Opportunities during scans with wait, read, and pricing progress plus a Cancel Scan button, and finish pricing if the Auction House closes after reading.
- Report external full scans (such as Auctionator's) in chat, show price age and scan status on Full Scan hover, and show Companion sync age in `/arb status`.
- Log recorded and newly learned recipes in chat, and stop repeating warnings for enchants and unsupported recipes.

### Companion

- Write synced prices as daily totals to shrink the login file (requires updating the addon too), and sync up to 12 faction markets instead of 6 neutral and faction markets.
- Show last sync age in `/arb status` and note in the tray menu that WoW loads synced prices on login or `/reload`.

## v0.7.1

### Addon

- Allow toggling **Crafting Cost**, **Best-case Crafting Cost**, **Vendor Profit**, and **Best-case Vendor Profit** independently in tooltips, plus compact, Shift, or always-on details.
- Move craft-list filters into the Auction House panel and add a setting to toggle crafting window profits.

## v0.7.0

### Addon

- Filter Opportunities and crafting window profits by a minimum profit, and color crafting window profits green or red (with uncertainty reasons on hover).
- Show scan age instead of a timestamp, show scan progress and cooldown on the Full Scan button, and report progress in chat during large scans.
- Keep waiting on slow full scans instead of timing out at 30 seconds, skip nonexistent items, and cap item-data retries at 2 seconds.

### Companion

- Retry failed syncs every 5 minutes and sync on sign-in or startup instead of waiting for the next game save.

## v0.6.0

### Addon

- Prune stored recipes when unlearning a profession, add `/arb forget <character>`, and ignore linked and guild profession windows.
- Key market and recipe data by WoW: Forever ruleset (`Normal`, `PvP`, `Roleplay`, `Roleplay PvP`, `Hardcore`) and character surname. Open each profession window once after updating.
- Fail fast and record the cooldown when the Auction House throttles a full scan.

### Companion

- Update WoW client auto-detection for `_forever_` and include TSM Forever realm and regional prices (excluding random-suffix gear).
