//! Forever's auction houses, and where the Collector keeps what it reads from them.
//!
//! Every region lists the same fifteen houses under every ruleset, with the same auctions whichever
//! ruleset the URL names, so each house is polled through Normal's, which every region has. Which
//! house serves which ruleset and faction came from matching each house's lowest prices against
//! TSM's labeled realm files.

use arbitrage_shared::{Faction, MarketId, Region, Ruleset};

use super::market_files::iso_date;

/// The Normal ruleset's ID, which every house is polled through.
const URL_RULESET: u16 = 2;

/// Every house a region lists: its ID, the ruleset it serves when known, and the faction it
/// serves. Blackwater houses serve both factions and take a larger cut, so the addon doesn't price
/// them. 112, 115 and 118 have been empty everywhere since launch; a Blizzard forum post says
/// they're Hardcore, which no region lists as a ruleset yet.
const HOUSES: [(u16, Option<Ruleset>, Faction); 15] = [
    (110, Some(Ruleset::Pvp), Faction::Alliance),
    (111, Some(Ruleset::Normal), Faction::Alliance),
    (112, None, Faction::Unknown),
    (113, Some(Ruleset::Pvp), Faction::Horde),
    (114, Some(Ruleset::Normal), Faction::Horde),
    (115, None, Faction::Unknown),
    (116, Some(Ruleset::Pvp), Faction::Neutral),
    (117, Some(Ruleset::Normal), Faction::Neutral),
    (118, None, Faction::Unknown),
    (119, Some(Ruleset::Roleplay), Faction::Alliance),
    (120, Some(Ruleset::Roleplay), Faction::Horde),
    (121, Some(Ruleset::Roleplay), Faction::Neutral),
    (123, Some(Ruleset::RoleplayPvp), Faction::Alliance),
    (124, Some(Ruleset::RoleplayPvp), Faction::Horde),
    (125, Some(Ruleset::RoleplayPvp), Faction::Neutral),
];

/// The regions named in a comma-separated list, or every region without one.
pub fn configured(list: Option<&str>) -> Vec<Region> {
    let Some(list) = list else {
        return Region::ALL.to_vec();
    };
    Region::ALL
        .into_iter()
        .filter(|region| list.split(',').any(|slug| slug.trim() == region.slug()))
        .collect()
}

/// Every house the region lists, each with the market it prices for a ruleset the region runs.
pub fn houses(region: Region) -> impl Iterator<Item = House> {
    HOUSES.into_iter().map(move |(id, ruleset, faction)| House {
        region,
        id,
        market: ruleset.and_then(|ruleset| MarketId::new(region, ruleset, faction)),
    })
}

pub fn sales_url(region: Region) -> String {
    format!("https://public-data.tradeskillmaster.com/forever/{region}/region/items.csv")
}

pub fn sales_key(region: Region) -> String {
    format!("regions/{region}/sales.json")
}

pub fn sales_archive_key(region: Region, updated_at: u64) -> String {
    format!("raw/tsm/{region}/{updated_at}.csv.gz")
}

pub fn today_key(market: MarketId) -> String {
    format!("markets/{market}/today.json")
}

pub fn latest_key(market: MarketId) -> String {
    format!("markets/{market}/latest.json")
}

pub fn day_key(market: MarketId, day: u64) -> String {
    format!("markets/{market}/days/{}.json", iso_date(day))
}

#[derive(Debug, Clone, Copy)]
pub enum Document {
    Auctions,
    Commodities,
}

impl Document {
    const fn name(self) -> &'static str {
        match self {
            Self::Auctions => "auctions",
            Self::Commodities => "commodities",
        }
    }
}

/// A house as one region polls it.
#[derive(Debug, Clone, Copy)]
pub struct House {
    pub region: Region,
    pub id: u16,
    /// The market it prices, if the addon prices it.
    pub market: Option<MarketId>,
}

impl House {
    pub fn url(self, document: Document) -> String {
        let commodities = match document {
            Document::Auctions => "",
            Document::Commodities => "/commodities",
        };
        format!(
            "https://{region}.api.blizzard.com/data/wow/ruleset/{URL_RULESET}/auctions/{id}{commodities}?namespace=dynamic-forever-{region}",
            region = self.region,
            id = self.id,
        )
    }

    pub fn archive_key(self, document: Document, last_modified: u64) -> String {
        format!(
            "raw/blizzard/{}/{}/{}/{last_modified}.json.gz",
            self.region,
            self.id,
            document.name()
        )
    }
}

#[cfg(test)]
mod tests {
    use arbitrage_shared::Region;

    use super::{
        Document, configured, day_key, houses, latest_key, sales_archive_key, sales_key, sales_url,
        today_key,
    };

    #[test]
    fn us_and_eu_price_eight_markets_and_kr_and_tw_four() {
        let markets = |region: Region| {
            houses(region)
                .filter_map(|house| house.market.map(|market| (house.id, today_key(market))))
                .collect::<Vec<_>>()
        };

        assert_eq!(
            markets(Region::Us),
            vec![
                (110, "markets/us/pvp/alliance/today.json".to_owned()),
                (111, "markets/us/normal/alliance/today.json".to_owned()),
                (113, "markets/us/pvp/horde/today.json".to_owned()),
                (114, "markets/us/normal/horde/today.json".to_owned()),
                (119, "markets/us/roleplay/alliance/today.json".to_owned()),
                (120, "markets/us/roleplay/horde/today.json".to_owned()),
                (
                    123,
                    "markets/us/roleplay-pvp/alliance/today.json".to_owned()
                ),
                (124, "markets/us/roleplay-pvp/horde/today.json".to_owned()),
            ]
        );
        assert_eq!(
            markets(Region::Kr)
                .into_iter()
                .map(|(id, _)| id)
                .collect::<Vec<_>>(),
            vec![110, 111, 113, 114]
        );
        assert_eq!(houses(Region::Tw).count(), 15);
    }

    #[test]
    fn documents_and_files_have_their_own_keys() {
        let house = houses(Region::Us).find(|house| house.id == 124).unwrap();
        let market = house.market.unwrap();

        assert_eq!(
            house.url(Document::Auctions),
            "https://us.api.blizzard.com/data/wow/ruleset/2/auctions/124?namespace=dynamic-forever-us"
        );
        assert_eq!(
            house.url(Document::Commodities),
            "https://us.api.blizzard.com/data/wow/ruleset/2/auctions/124/commodities?namespace=dynamic-forever-us"
        );
        assert_eq!(
            house.archive_key(Document::Commodities, 1_795_000_000),
            "raw/blizzard/us/124/commodities/1795000000.json.gz"
        );
        assert_eq!(
            day_key(market, 20_770),
            "markets/us/roleplay-pvp/horde/days/2026-11-13.json"
        );
        assert_eq!(
            latest_key(market),
            "markets/us/roleplay-pvp/horde/latest.json"
        );
        assert_eq!(
            sales_url(Region::Us),
            "https://public-data.tradeskillmaster.com/forever/us/region/items.csv"
        );
        assert_eq!(sales_key(Region::Us), "regions/us/sales.json");
        assert_eq!(
            sales_archive_key(Region::Us, 1_794_473_469),
            "raw/tsm/us/1794473469.csv.gz"
        );
    }

    #[test]
    fn a_region_list_narrows_the_regions_polled() {
        let slugs = |list: Option<&str>| {
            configured(list)
                .into_iter()
                .map(Region::slug)
                .collect::<Vec<_>>()
        };

        assert_eq!(slugs(None), vec!["us", "eu", "kr", "tw"]);
        assert_eq!(slugs(Some("us")), vec!["us"]);
        assert_eq!(slugs(Some("tw, eu,xx")), vec!["eu", "tw"]);
    }
}
