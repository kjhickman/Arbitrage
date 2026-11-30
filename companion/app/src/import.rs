//! What the addon loads at login: each played market's prices, added up by day from the synced
//! files, and each region's sales.

use std::collections::{BTreeMap, BTreeSet};

use arbitrage_shared::{DayFile, DbKey, Faction, ItemId, Latest, Sales, Totals};

/// The addon holds each of a day's values as one number, `total * PER_DAY + count`. A day has at
/// most 24 snapshots, and 24 of the highest buyout the game allows stay below the 2^53 that Lua
/// holds exactly.
const PER_DAY: u64 = 1024;

#[derive(Debug, Default)]
pub struct Import {
    /// By the realm name the addon saves.
    pub realms: BTreeMap<String, ImportRealm>,
    /// By the number `GetCurrentRegion()` returns.
    pub regions: BTreeMap<u32, Sales>,
}

#[derive(Debug, Default)]
pub struct ImportRealm {
    /// The number `GetCurrentRegion()` returns, since realm names repeat across regions.
    pub region: u32,
    pub markets: BTreeMap<Faction, ImportMarket>,
}

#[derive(Debug, Default)]
pub struct ImportMarket {
    /// Every snapshot the days hold, by Unix time.
    pub snapshots: BTreeSet<u64>,
    pub items: BTreeMap<DbKey, ImportItem>,
    /// The newest snapshot's lowest buyouts.
    pub buyouts: Option<Latest>,
}

#[derive(Debug, Default, PartialEq, Eq)]
pub struct ImportItem {
    /// The newest snapshot that listed the item, which the addon shows as Last Seen.
    pub last_seen: u64,
    /// Each day's market value, buyout and quantity, packed, by day number.
    pub days: BTreeMap<u64, [u64; 3]>,
}

impl Import {
    /// The import market for a realm the addon saves.
    pub fn market_mut(&mut self, region: u32, realm: &str, faction: Faction) -> &mut ImportMarket {
        self.realms
            .entry(realm.to_owned())
            .or_insert_with(|| ImportRealm {
                region,
                ..ImportRealm::default()
            })
            .markets
            .entry(faction)
            .or_default()
    }
}

impl ImportMarket {
    /// Adds a day's totals, leaving out grey items. Every snapshot that listed a key recorded all
    /// three of its values, so each counts its snapshots once.
    pub fn add_day(&mut self, day: DayFile, grey: &BTreeSet<ItemId>) {
        self.snapshots.extend(&day.snapshots);
        for (key, Totals(last_seen, seen, market_value, buyout, quantity)) in day.items {
            if is_grey(&key, grey) {
                continue;
            }
            let item = self.items.entry(key).or_default();
            item.last_seen = item.last_seen.max(last_seen);
            item.days.insert(
                day.day,
                [market_value, buyout, quantity].map(|total| total * PER_DAY + seen),
            );
        }
    }

    /// Sets the newest buyouts, leaving out grey items.
    pub fn set_buyouts(&mut self, mut latest: Latest, grey: &BTreeSet<ItemId>) {
        latest.prices.retain(|key, _| !is_grey(key, grey));
        self.buyouts = Some(latest);
    }
}

fn is_grey(key: &DbKey, grey: &BTreeSet<ItemId>) -> bool {
    key.item_id().is_some_and(|id| grey.contains(&id))
}

#[cfg(test)]
mod tests {
    use std::collections::{BTreeMap, BTreeSet};

    use arbitrage_shared::{DayFile, DbKey, ItemId, Latest, Totals};

    use super::{ImportItem, ImportMarket};

    fn day(number: u64, snapshots: &[u64], items: &[(&str, Totals)]) -> DayFile {
        DayFile {
            day: number,
            snapshots: snapshots.iter().copied().collect(),
            items: items
                .iter()
                .map(|(key, totals)| (DbKey::new(*key), *totals))
                .collect(),
        }
    }

    #[test]
    fn days_pack_each_value_with_the_snapshots_that_listed_it() {
        let grey = BTreeSet::from([ItemId::new(3_300).unwrap()]);
        let mut market = ImportMarket::default();
        market.add_day(
            day(
                20_786,
                &[100, 200],
                &[
                    ("2589", Totals(200, 2, 26, 21, 70)),
                    ("equip:3300:12720", Totals(200, 1, 9, 9, 1)),
                ],
            ),
            &grey,
        );
        market.add_day(
            day(20_787, &[300], &[("2589", Totals(300, 1, 14, 11, 30))]),
            &grey,
        );

        assert_eq!(market.snapshots, BTreeSet::from([100, 200, 300]));
        assert_eq!(
            market.items,
            BTreeMap::from([(
                DbKey::new("2589"),
                ImportItem {
                    last_seen: 300,
                    days: BTreeMap::from([
                        (20_786, [26 * 1024 + 2, 21 * 1024 + 2, 70 * 1024 + 2]),
                        (20_787, [14 * 1024 + 1, 11 * 1024 + 1, 30 * 1024 + 1]),
                    ]),
                }
            )])
        );

        market.set_buyouts(
            Latest {
                at: 300,
                prices: BTreeMap::from([(DbKey::new("2589"), 11), (DbKey::new("3300"), 4)]),
            },
            &grey,
        );
        assert_eq!(
            market.buyouts.unwrap().prices,
            BTreeMap::from([(DbKey::new("2589"), 11)])
        );
    }
}
