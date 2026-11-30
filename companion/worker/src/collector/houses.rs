//! Forever's auction houses, and where the Collector keeps what it reads from them.
//!
//! Every region lists the same fifteen houses under every ruleset, with the same auctions whichever
//! ruleset the URL names, so each house is polled through Normal's, which every region has. Which
//! house serves which ruleset and faction came from matching each house's lowest prices against
//! TSM's labeled realm files.

use arbitrage_shared::Faction;

use super::market_files::iso_date;

/// The Normal ruleset's ID, which every house is polled through.
const URL_RULESET: u16 = 2;

const ALLIANCE: Option<Faction> = Some(Faction::Alliance);
const HORDE: Option<Faction> = Some(Faction::Horde);
const BLACKWATER: Option<Faction> = None;

/// Every house a region lists: its ID, the ruleset it serves when known, and the faction whose
/// market it is. Blackwater houses serve both factions and take a larger cut, so the addon doesn't
/// price them. 112, 115 and 118 have been empty everywhere since launch; a Blizzard forum post
/// says they're Hardcore, which no region lists as a ruleset yet.
const HOUSES: [(u16, Option<&str>, Option<Faction>); 15] = [
    (110, Some("pvp"), ALLIANCE),
    (111, Some("normal"), ALLIANCE),
    (112, None, None),
    (113, Some("pvp"), HORDE),
    (114, Some("normal"), HORDE),
    (115, None, None),
    (116, Some("pvp"), BLACKWATER),
    (117, Some("normal"), BLACKWATER),
    (118, None, None),
    (119, Some("roleplay"), ALLIANCE),
    (120, Some("roleplay"), HORDE),
    (121, Some("roleplay"), BLACKWATER),
    (123, Some("roleplay-pvp"), ALLIANCE),
    (124, Some("roleplay-pvp"), HORDE),
    (125, Some("roleplay-pvp"), BLACKWATER),
];

const ALL_RULESETS: &[&str] = &["normal", "pvp", "roleplay", "roleplay-pvp"];
const NORMAL_AND_PVP: &[&str] = &["normal", "pvp"];

#[derive(Debug, Clone, Copy)]
pub struct Region {
    pub slug: &'static str,
    rulesets: &'static [&'static str],
}

pub const REGIONS: [Region; 4] = [
    Region {
        slug: "us",
        rulesets: ALL_RULESETS,
    },
    Region {
        slug: "eu",
        rulesets: ALL_RULESETS,
    },
    Region {
        slug: "kr",
        rulesets: NORMAL_AND_PVP,
    },
    Region {
        slug: "tw",
        rulesets: NORMAL_AND_PVP,
    },
];

/// The regions named in a comma-separated list, or every region without one.
pub fn configured(list: Option<&str>) -> Vec<Region> {
    let Some(list) = list else {
        return REGIONS.to_vec();
    };
    REGIONS
        .into_iter()
        .filter(|region| list.split(',').any(|slug| slug.trim() == region.slug))
        .collect()
}

impl Region {
    pub fn houses(self) -> impl Iterator<Item = House> {
        HOUSES.into_iter().map(move |(id, ruleset, faction)| House {
            region: self.slug,
            id,
            market: ruleset
                .filter(|ruleset| self.rulesets.contains(ruleset))
                .zip(faction)
                .map(|(ruleset, faction)| Market {
                    region: self.slug,
                    ruleset,
                    faction,
                }),
        })
    }

    pub fn sales_url(self) -> String {
        format!(
            "https://public-data.tradeskillmaster.com/forever/{}/region/items.csv",
            self.slug
        )
    }

    pub fn sales_key(self) -> String {
        format!("regions/{}/sales.json", self.slug)
    }

    pub fn sales_archive_key(self, updated_at: u64) -> String {
        format!("raw/tsm/{}/{updated_at}.csv.gz", self.slug)
    }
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
    pub region: &'static str,
    pub id: u16,
    /// The market it prices, if the addon prices it.
    pub market: Option<Market>,
}

impl House {
    pub fn url(&self, document: Document) -> String {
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

    pub fn archive_key(&self, document: Document, last_modified: u64) -> String {
        format!(
            "raw/blizzard/{}/{}/{}/{last_modified}.json.gz",
            self.region,
            self.id,
            document.name()
        )
    }
}

/// One region's faction market on one ruleset.
#[derive(Debug, Clone, Copy)]
pub struct Market {
    region: &'static str,
    ruleset: &'static str,
    faction: Faction,
}

impl Market {
    fn file(&self, name: &str) -> String {
        format!(
            "markets/{}/{}/{}/{name}",
            self.region,
            self.ruleset,
            self.faction.name().to_ascii_lowercase()
        )
    }

    pub fn today_key(&self) -> String {
        self.file("today.json")
    }

    pub fn latest_key(&self) -> String {
        self.file("latest.json")
    }

    pub fn day_key(&self, day: u64) -> String {
        self.file(&format!("days/{}.json", iso_date(day)))
    }
}

#[cfg(test)]
mod tests {
    use super::{Document, REGIONS, configured};

    #[test]
    fn us_and_eu_price_eight_markets_and_kr_and_tw_four() {
        let markets = |slug: &str| {
            REGIONS
                .into_iter()
                .find(|region| region.slug == slug)
                .unwrap()
                .houses()
                .filter_map(|house| house.market.map(|market| (house.id, market.today_key())))
                .collect::<Vec<_>>()
        };

        assert_eq!(
            markets("us"),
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
            markets("kr")
                .into_iter()
                .map(|(id, _)| id)
                .collect::<Vec<_>>(),
            vec![110, 111, 113, 114]
        );
        assert_eq!(REGIONS[3].houses().count(), 15);
    }

    #[test]
    fn documents_and_files_have_their_own_keys() {
        let us = REGIONS[0];
        let house = us.houses().find(|house| house.id == 124).unwrap();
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
            market.day_key(20_770),
            "markets/us/roleplay-pvp/horde/days/2026-11-13.json"
        );
        assert_eq!(
            market.latest_key(),
            "markets/us/roleplay-pvp/horde/latest.json"
        );
        assert_eq!(
            us.sales_url(),
            "https://public-data.tradeskillmaster.com/forever/us/region/items.csv"
        );
        assert_eq!(us.sales_key(), "regions/us/sales.json");
        assert_eq!(
            us.sales_archive_key(1_794_473_469),
            "raw/tsm/us/1794473469.csv.gz"
        );
    }

    #[test]
    fn a_region_list_narrows_the_regions_polled() {
        let slugs = |list: Option<&str>| {
            configured(list)
                .into_iter()
                .map(|region| region.slug)
                .collect::<Vec<_>>()
        };

        assert_eq!(slugs(None), vec!["us", "eu", "kr", "tw"]);
        assert_eq!(slugs(Some("us")), vec!["us"]);
        assert_eq!(slugs(Some("tw, eu,xx")), vec!["eu", "tw"]);
    }
}
