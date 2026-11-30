//! Forever's markets, and the files the Worker keeps each market's prices and each region's sales
//! in. The companion syncs those files and builds the addon's import from them.

use std::{
    collections::{BTreeMap, BTreeSet},
    fmt,
};

use serde::{Deserialize, Deserializer, Serialize, Serializer, de};

use crate::database::{DbKey, Faction, ItemId, Timestamp};

/// Finished days kept before today. The addon's market value window runs from the day fourteen
/// days ago through today.
pub const RETAINED_DAYS: u64 = 14;

/// A Forever region, numbered as the addon's `GetCurrentRegion()` numbers it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Region {
    Us = 1,
    Kr = 2,
    Eu = 3,
    Tw = 4,
}

impl Region {
    pub const ALL: [Self; 4] = [Self::Us, Self::Eu, Self::Kr, Self::Tw];

    #[must_use]
    pub fn from_number(number: u32) -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|&region| region as u32 == number)
    }

    #[must_use]
    pub const fn slug(self) -> &'static str {
        match self {
            Self::Us => "us",
            Self::Eu => "eu",
            Self::Kr => "kr",
            Self::Tw => "tw",
        }
    }

    fn from_slug(slug: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|region| region.slug() == slug)
    }
}

impl fmt::Display for Region {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(self.slug())
    }
}

/// A realm's ruleset, which the addon names its realm by, since every Forever realm of a ruleset
/// shares its Auction House.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Ruleset {
    Normal,
    Pvp,
    Roleplay,
    RoleplayPvp,
}

impl Ruleset {
    const ALL: [Self; 4] = [Self::Normal, Self::Pvp, Self::Roleplay, Self::RoleplayPvp];

    /// The realm name the addon saves, from `src/Realm.lua`.
    #[must_use]
    pub const fn realm(self) -> &'static str {
        match self {
            Self::Normal => "Normal",
            Self::Pvp => "PvP",
            Self::Roleplay => "Roleplay",
            Self::RoleplayPvp => "Roleplay PvP",
        }
    }

    /// The ruleset a realm name the addon saves names. Hardcore has no market yet.
    #[must_use]
    pub fn from_realm(realm: &str) -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|ruleset| ruleset.realm() == realm)
    }

    const fn slug(self) -> &'static str {
        match self {
            Self::Normal => "normal",
            Self::Pvp => "pvp",
            Self::Roleplay => "roleplay",
            Self::RoleplayPvp => "roleplay-pvp",
        }
    }

    fn from_slug(slug: &str) -> Option<Self> {
        Self::ALL.into_iter().find(|ruleset| ruleset.slug() == slug)
    }
}

/// One faction's market on one region's ruleset, which the Worker prices and the companion syncs.
/// It's named by its path among the Worker's files, such as `us/pvp/horde`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct MarketId {
    region: Region,
    ruleset: Ruleset,
    faction: Faction,
}

impl MarketId {
    /// The market, when the region runs the ruleset and the faction has a market of its own. Korea
    /// and Taiwan have no roleplay realms, and the addon doesn't price neutral Auction Houses.
    #[must_use]
    pub const fn new(region: Region, ruleset: Ruleset, faction: Faction) -> Option<Self> {
        let runs_ruleset = matches!(region, Region::Us | Region::Eu)
            || matches!(ruleset, Ruleset::Normal | Ruleset::Pvp);
        if runs_ruleset && matches!(faction, Faction::Alliance | Faction::Horde) {
            Some(Self {
                region,
                ruleset,
                faction,
            })
        } else {
            None
        }
    }

    /// The market of a realm the addon saves, by the region number it saves with it.
    #[must_use]
    pub fn from_addon(region: u32, realm: &str, faction: Faction) -> Option<Self> {
        Self::new(
            Region::from_number(region)?,
            Ruleset::from_realm(realm)?,
            faction,
        )
    }

    /// The market a path such as `us/pvp/horde` names.
    #[must_use]
    pub fn from_path(path: &str) -> Option<Self> {
        let [region, ruleset, faction] = path.split('/').collect::<Vec<_>>()[..] else {
            return None;
        };
        let faction = match faction {
            "alliance" => Faction::Alliance,
            "horde" => Faction::Horde,
            _ => return None,
        };
        Self::new(
            Region::from_slug(region)?,
            Ruleset::from_slug(ruleset)?,
            faction,
        )
    }
}

impl fmt::Display for MarketId {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(
            formatter,
            "{}/{}/{}",
            self.region,
            self.ruleset.slug(),
            self.faction.name().to_ascii_lowercase()
        )
    }
}

impl Serialize for MarketId {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.collect_str(self)
    }
}

impl<'de> Deserialize<'de> for MarketId {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        let path = String::deserialize(deserializer)?;
        Self::from_path(&path).ok_or_else(|| de::Error::custom("a Forever market"))
    }
}

/// A key's totals over the day's snapshots, `(last_seen, seen, market_value, buyout, quantity)`.
///
/// They're written as a list so a market's tens of thousands of keys stay small. `last_seen` is the
/// newest snapshot that listed the key and `seen` how many did; each of those listed a market
/// value, a lowest Buyout, and a quantity, which the rest add up.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Totals(pub u64, pub u64, pub u64, pub u64, pub u64);

/// A UTC day's snapshots of a market, added up per key.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DayFile {
    /// Unix time / 86400, as the addon counts days.
    pub day: u64,
    /// The snapshots it holds, by Unix time.
    pub snapshots: BTreeSet<u64>,
    pub items: BTreeMap<DbKey, Totals>,
}

/// A market's newest snapshot's lowest Buyout per key. A key it doesn't list wasn't listed.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Latest {
    pub at: u64,
    pub prices: BTreeMap<DbKey, u64>,
}

/// A region's sales from TSM, as each item's `[avgSalePrice, saleRate, soldPerDay]`.
///
/// They're the average price it sells for in copper, the share of its auctions that sell, and the
/// units sold a day, both rates in the thousandths TSM publishes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Sales {
    pub at: Timestamp,
    pub items: BTreeMap<ItemId, [u64; 3]>,
}

#[cfg(test)]
mod tests {
    use std::collections::{BTreeMap, BTreeSet};

    use super::{DayFile, MarketId, Region, Ruleset, Sales, Totals};
    use crate::database::{DbKey, Faction, ItemId, Timestamp};

    #[test]
    fn regions_go_by_the_addons_numbers() {
        for (number, slug) in [(1, "us"), (2, "kr"), (3, "eu"), (4, "tw")] {
            let region = Region::from_number(number).unwrap();
            assert_eq!(region.slug(), slug);
            assert_eq!(Region::from_slug(slug), Some(region));
        }
        assert_eq!(Region::from_number(5), None);
    }

    #[test]
    fn rulesets_go_by_the_addons_realm_names() {
        for (realm, slug) in [
            ("Normal", "normal"),
            ("PvP", "pvp"),
            ("Roleplay", "roleplay"),
            ("Roleplay PvP", "roleplay-pvp"),
        ] {
            let ruleset = Ruleset::from_realm(realm).unwrap();
            assert_eq!(ruleset.realm(), realm);
            assert_eq!(Ruleset::from_slug(slug), Some(ruleset));
        }
        assert_eq!(Ruleset::from_realm("Hardcore"), None);
    }

    #[test]
    fn only_priced_markets_have_ids() {
        let market = MarketId::from_addon(1, "Roleplay PvP", Faction::Horde).unwrap();
        assert_eq!(market.to_string(), "us/roleplay-pvp/horde");
        assert_eq!(
            MarketId::from_addon(2, "PvP", Faction::Alliance).map(|market| market.to_string()),
            Some("kr/pvp/alliance".to_owned())
        );

        assert_eq!(MarketId::from_addon(2, "Roleplay", Faction::Horde), None);
        assert_eq!(MarketId::from_addon(1, "Hardcore", Faction::Horde), None);
        assert_eq!(MarketId::from_addon(1, "PvP", Faction::Neutral), None);
        assert_eq!(MarketId::from_addon(9, "PvP", Faction::Horde), None);
    }

    #[test]
    fn markets_are_written_as_their_paths() {
        let market = MarketId::from_path("eu/normal/alliance").unwrap();
        assert_eq!(
            serde_json::to_string(&market).unwrap(),
            r#""eu/normal/alliance""#
        );
        assert_eq!(
            serde_json::from_str::<MarketId>(r#""eu/normal/alliance""#).unwrap(),
            market
        );
        for path in [
            "eu/normal",
            "eu/normal/alliance/x",
            "eu/normal/neutral",
            "kr/roleplay/horde",
            "EU/normal/alliance",
        ] {
            assert_eq!(MarketId::from_path(path), None, "{path}");
        }
    }

    #[test]
    fn files_keep_totals_and_sales_as_short_lists() {
        let day = DayFile {
            day: 20_787,
            snapshots: BTreeSet::from([1_795_996_860]),
            items: BTreeMap::from([(DbKey::new("2589"), Totals(1_795_996_860, 1, 12, 10, 40))]),
        };
        let json = serde_json::to_string(&day).unwrap();
        assert_eq!(
            json,
            r#"{"day":20787,"snapshots":[1795996860],"items":{"2589":[1795996860,1,12,10,40]}}"#
        );
        assert_eq!(serde_json::from_str::<DayFile>(&json).unwrap(), day);

        let sales = Sales {
            at: Timestamp::new(1_794_473_469).unwrap(),
            items: BTreeMap::from([(ItemId::new(785).unwrap(), [40, 887, 1_554_024])]),
        };
        let json = serde_json::to_string(&sales).unwrap();
        assert_eq!(
            json,
            r#"{"at":1794473469,"items":{"785":[40,887,1554024]}}"#
        );
        assert_eq!(serde_json::from_str::<Sales>(&json).unwrap(), sales);
    }
}
