//! Reads a house's auctions and commodities one auction at a time, keying each listing the way a
//! Full Scan does, then prices every key.

use std::{borrow::Cow, collections::BTreeMap, collections::HashMap, fmt};

use arbitrage_shared::DbKey;
use serde::{
    Deserialize, Deserializer,
    de::{DeserializeSeed, IgnoredAny, MapAccess, SeqAccess, Visitor},
};

use super::market_value::Listings;

/// An item ID, and the bonus ID naming its random enchant, or 0 for the item ID's own key.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
struct Key {
    item: u32,
    bonus: u32,
}

impl Key {
    fn db_key(self) -> DbKey {
        if self.bonus == 0 {
            DbKey::new(self.item.to_string())
        } else {
            DbKey::new(format!("equip:{}:{}", self.item, self.bonus))
        }
    }
}

/// A listing, as auctions (`buyout` for the whole auction) and commodities (`unit_price`) give it.
/// Every other field is skipped.
#[derive(Deserialize)]
struct Auction {
    item: Item,
    buyout: Option<u64>,
    unit_price: Option<u64>,
    quantity: u64,
}

#[derive(Deserialize)]
struct Item {
    id: u32,
    #[serde(default)]
    bonus_lists: Vec<u32>,
}

/// What one snapshot saw of a key.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Priced {
    pub market_value: u64,
    pub buyout: u64,
    pub quantity: u64,
}

/// One snapshot's listings by key, from its documents.
#[derive(Debug, Default)]
pub struct Snapshot {
    listings: HashMap<Key, Listings>,
}

impl Snapshot {
    /// Adds a house document's `auctions`. An empty house has none.
    pub fn read(&mut self, document: &[u8]) -> serde_json::Result<()> {
        let mut deserializer = serde_json::Deserializer::from_slice(document);
        Document(self).deserialize(&mut deserializer)?;
        deserializer.end()
    }

    /// Lists an auction under its item ID and, when it has exactly one bonus ID, under that random
    /// enchant too, as `src/Keys.lua` keys gear. Bid-only auctions have no price to list.
    fn add(&mut self, auction: &Auction) {
        if auction.quantity == 0 {
            return;
        }
        let Some(price) = auction.unit_price.or_else(|| {
            auction
                .buyout
                .map(|buyout| buyout.div_ceil(auction.quantity))
        }) else {
            return;
        };
        let item = auction.item.id;
        self.listings
            .entry(Key { item, bonus: 0 })
            .or_default()
            .add(price, auction.quantity);
        if let [bonus] = auction.item.bonus_lists[..] {
            self.listings
                .entry(Key { item, bonus })
                .or_default()
                .add(price, auction.quantity);
        }
    }

    pub fn price(self) -> BTreeMap<DbKey, Priced> {
        self.listings
            .into_iter()
            .filter_map(|(key, listings)| {
                let buyout = listings.lowest_price()?;
                Some((
                    key.db_key(),
                    Priced {
                        // Listings always have a value; a single price is its own.
                        market_value: listings.market_value().unwrap_or(buyout),
                        buyout,
                        quantity: listings.quantity(),
                    },
                ))
            })
            .collect()
    }
}

/// A house document, read for its `auctions` array.
struct Document<'a>(&'a mut Snapshot);

impl<'de> DeserializeSeed<'de> for Document<'_> {
    type Value = ();

    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<(), D::Error> {
        deserializer.deserialize_map(self)
    }
}

impl<'de> Visitor<'de> for Document<'_> {
    type Value = ();

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("an auction house document")
    }

    fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<(), A::Error> {
        while let Some(key) = map.next_key::<Cow<'de, str>>()? {
            if key == "auctions" {
                map.next_value_seed(Auctions(&mut *self.0))?;
            } else {
                map.next_value::<IgnoredAny>()?;
            }
        }
        Ok(())
    }
}

/// Lists each auction as it's read, so a house's tens of thousands are never held at once.
struct Auctions<'a>(&'a mut Snapshot);

impl<'de> DeserializeSeed<'de> for Auctions<'_> {
    type Value = ();

    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<(), D::Error> {
        deserializer.deserialize_seq(self)
    }
}

impl<'de> Visitor<'de> for Auctions<'_> {
    type Value = ();

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("a list of auctions")
    }

    fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<(), A::Error> {
        while let Some(auction) = seq.next_element::<Auction>()? {
            self.0.add(&auction);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeMap;

    use arbitrage_shared::DbKey;

    use super::{Priced, Snapshot};

    fn priced(market_value: u64, buyout: u64, quantity: u64) -> Priced {
        Priced {
            market_value,
            buyout,
            quantity,
        }
    }

    #[test]
    fn auctions_and_commodities_price_together_by_item_and_random_enchant() {
        let auctions = br#"{
            "_links": {"self": {"href": "https://us.api.blizzard.com/"}},
            "id": 114,
            "auctions": [
                {"id": 1, "item": {"id": 15653, "context": 1, "bonus_lists": [12720], "modifiers": [{"type": 28, "value": 4549}]}, "buyout": 9000, "quantity": 1, "time_left": "LONG"},
                {"id": 2, "item": {"id": 15653, "bonus_lists": [12725]}, "buyout": 12000, "quantity": 1, "time_left": "SHORT"},
                {"id": 3, "item": {"id": 15653, "bonus_lists": [12720, 1]}, "buyout": 8000, "quantity": 1, "time_left": "SHORT"},
                {"id": 4, "item": {"id": 4306}, "bid": 50, "quantity": 1, "time_left": "SHORT"},
                {"id": 5, "item": {"id": 4306}, "buyout": 450, "quantity": 2, "time_left": "MEDIUM"}
            ],
            "commodities": {"href": "https://us.api.blizzard.com/"}
        }"#;
        let commodities = br#"{"auctions": [
            {"id": 6, "item": {"id": 2589}, "quantity": 20, "unit_price": 12, "time_left": "LONG"},
            {"id": 7, "item": {"id": 2589}, "quantity": 5, "unit_price": 10, "time_left": "LONG"}
        ]}"#;

        let mut snapshot = Snapshot::default();
        snapshot.read(auctions).unwrap();
        snapshot.read(commodities).unwrap();

        assert_eq!(
            snapshot.price(),
            BTreeMap::from([
                // A whole auction's buyout is priced per unit, and bid-only auctions are skipped.
                (DbKey::new("4306"), priced(225, 225, 2)),
                (DbKey::new("2589"), priced(10, 10, 25)),
                // The item ID covers every enchant, including one with two bonus IDs.
                (DbKey::new("15653"), priced(8000, 8000, 3)),
                (DbKey::new("equip:15653:12720"), priced(9000, 9000, 1)),
                (DbKey::new("equip:15653:12725"), priced(12000, 12000, 1)),
            ])
        );
    }

    #[test]
    fn an_empty_house_has_nothing_to_price() {
        let mut snapshot = Snapshot::default();
        snapshot
            .read(br#"{"_links": {}, "id": 112, "name": "Alliance Auction House"}"#)
            .unwrap();

        assert!(snapshot.price().is_empty());
    }

    #[test]
    fn a_truncated_or_malformed_document_fails() {
        for document in [
            &br#"{"auctions": [{"item": {"id": 1}, "buyout": 5, "quantity": 1}"#[..],
            br#"{"auctions": [{"item": {"id": 1}, "buyout": 5}]}"#,
            b"[]",
            br#"{"auctions": []} trailing"#,
        ] {
            assert!(Snapshot::default().read(document).is_err());
        }
    }
}
