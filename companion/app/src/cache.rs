//! The files the Worker synced, kept per account so each sync downloads only what changed. Each
//! market keeps its finished days, its `today` and its `latest`, and each region its sales.

use std::{
    collections::BTreeSet,
    env, fs, io,
    path::{Path, PathBuf},
};

use arbitrage_shared::{
    DayFile, ItemId, Latest, MarketId, RETAINED_DAYS, Region, Sales,
    sync::{MarketRequest, RegionRequest, Response, Versioned},
};
use base64::{Engine as _, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::{Serialize, de::DeserializeOwned};
use sha2::{Digest, Sha256};

use crate::{import::ImportMarket, saved_variables::replace, settings};

/// Version 3 holds the Worker's files as it sends them.
const CACHE_VERSION: &str = "v3";
/// Older caches held scans, which nothing syncs any more.
const OLDER_CACHE_VERSIONS: [&str; 2] = ["v1", "v2"];
const MARKETS_DIR: &str = "markets";
const DAYS_DIR: &str = "days";
const REGIONS_DIR: &str = "regions";
const TODAY_FILE: &str = "today.json";
const LATEST_FILE: &str = "latest.json";

#[derive(Debug, Clone)]
pub struct Cache {
    root: PathBuf,
}

impl Cache {
    pub fn for_account(account_id: &str) -> Self {
        let base = settings::app_data_directory()
            .unwrap_or_else(|| env::temp_dir().join("Arbitrage Companion"))
            .join("cache");
        for version in OLDER_CACHE_VERSIONS {
            let _ = fs::remove_dir_all(base.join(version));
        }
        Self::in_directory(base.join(CACHE_VERSION).join(short_hash(account_id)))
    }

    pub const fn in_directory(root: PathBuf) -> Self {
        Self { root }
    }

    /// What it holds of a market, as the Worker asks.
    pub fn market_request(&self, market: MarketId) -> MarketRequest {
        let dir = self.market_dir(market);
        MarketRequest {
            market,
            days: day_numbers(&dir),
            today_version: version(&dir.join(TODAY_FILE)),
            latest_version: version(&dir.join(LATEST_FILE)),
        }
    }

    /// What it holds of a region's sales, as the Worker asks.
    pub fn region_request(&self, region: Region) -> RegionRequest {
        RegionRequest {
            region,
            sales_version: version(&self.sales_path(region)),
        }
    }

    /// Saves what one sync round brought, so a sync that stops partway keeps it.
    pub fn store(&self, response: &Response) -> io::Result<()> {
        for market in &response.markets {
            let dir = self.market_dir(market.market);
            for day in &market.days {
                write_json(&dir.join(DAYS_DIR).join(day_file(day.day)), day)?;
            }
            if let Some(today) = &market.today {
                write_json(&dir.join(TODAY_FILE), today)?;
            }
            if let Some(latest) = &market.latest {
                write_json(&dir.join(LATEST_FILE), latest)?;
            }
        }
        for region in &response.regions {
            write_json(&self.sales_path(region.region), &region.sales)?;
        }
        Ok(())
    }

    /// Drops the days the Worker no longer keeps before `today`, and the markets that aren't synced
    /// any more.
    pub fn prune(&self, markets: &BTreeSet<MarketId>, today: u64) {
        let kept: BTreeSet<String> = markets.iter().map(|&market| dir_name(market)).collect();
        let Ok(entries) = fs::read_dir(self.root.join(MARKETS_DIR)) else {
            return;
        };
        for entry in entries.flatten() {
            if !kept.contains(&*entry.file_name().to_string_lossy()) {
                let _ = fs::remove_dir_all(entry.path());
                continue;
            }
            let days = entry.path().join(DAYS_DIR);
            for day in day_numbers(&entry.path()) {
                if day + RETAINED_DAYS < today {
                    let _ = fs::remove_file(days.join(day_file(day)));
                }
            }
        }
    }

    /// Adds a market's days, today included, and its newest buyouts to the import.
    pub fn add_to_import(
        &self,
        market: MarketId,
        target: &mut ImportMarket,
        grey: &BTreeSet<ItemId>,
    ) -> io::Result<()> {
        let dir = self.market_dir(market);
        for day in day_numbers(&dir) {
            target.add_day(read_json(&dir.join(DAYS_DIR).join(day_file(day)))?, grey);
        }
        if let Some(today) = read_versioned::<DayFile>(&dir.join(TODAY_FILE))? {
            target.add_day(today, grey);
        }
        if let Some(latest) = read_versioned::<Latest>(&dir.join(LATEST_FILE))? {
            target.set_buyouts(latest, grey);
        }
        Ok(())
    }

    pub fn sales(&self, region: Region) -> io::Result<Option<Sales>> {
        read_versioned(&self.sales_path(region))
    }

    fn market_dir(&self, market: MarketId) -> PathBuf {
        self.root.join(MARKETS_DIR).join(dir_name(market))
    }

    fn sales_path(&self, region: Region) -> PathBuf {
        self.root
            .join(REGIONS_DIR)
            .join(format!("{}.json", region.slug()))
    }
}

/// A market's folder, named by its path with `_` for `/`, such as `us_pvp_horde`.
fn dir_name(market: MarketId) -> String {
    market.to_string().replace('/', "_")
}

fn day_file(day: u64) -> String {
    format!("{day}.json")
}

/// The days a market's folder holds, oldest first.
fn day_numbers(dir: &Path) -> BTreeSet<u64> {
    let Ok(entries) = fs::read_dir(dir.join(DAYS_DIR)) else {
        return BTreeSet::new();
    };
    entries
        .flatten()
        .filter_map(|entry| {
            entry
                .file_name()
                .to_str()?
                .strip_suffix(".json")?
                .parse()
                .ok()
        })
        .collect()
}

/// The version of a file it holds. One that can't be read isn't held, so the Worker sends it again.
fn version(path: &Path) -> Option<String> {
    let bytes = fs::read(path).ok()?;
    serde_json::from_slice::<Versioned<serde::de::IgnoredAny>>(&bytes)
        .ok()
        .map(|held| held.version)
}

fn read_versioned<T: DeserializeOwned>(path: &Path) -> io::Result<Option<T>> {
    if !fs::exists(path)? {
        return Ok(None);
    }
    read_json::<Versioned<T>>(path).map(|held| Some(held.file))
}

/// Reads a cached file. One that can't be read is deleted, so the next sync downloads it again.
fn read_json<T: DeserializeOwned>(path: &Path) -> io::Result<T> {
    fs::read(path)
        .and_then(|bytes| serde_json::from_slice(&bytes).map_err(io::Error::other))
        .inspect_err(|_| {
            let _ = fs::remove_file(path);
        })
}

fn write_json(path: &Path, value: &impl Serialize) -> io::Result<()> {
    if let Some(dir) = path.parent() {
        fs::create_dir_all(dir)?;
    }
    replace(path, &serde_json::to_vec(value).map_err(io::Error::other)?)
}

/// A filename-safe name for a key: 128 bits of its SHA-256.
fn short_hash(input: &str) -> String {
    URL_SAFE_NO_PAD.encode(&Sha256::digest(input.as_bytes())[..16])
}

#[cfg(test)]
pub mod tests {
    use std::collections::{BTreeMap, BTreeSet};

    use arbitrage_shared::{
        DayFile, DbKey, Latest, MarketId, Region, Sales, Timestamp, Totals,
        sync::{MarketResponse, RegionResponse, Response, Versioned},
    };

    use super::Cache;
    use crate::{import::ImportMarket, saved_variables::temp};

    const D: u64 = 20_787;

    pub fn day(number: u64) -> DayFile {
        DayFile {
            day: number,
            snapshots: BTreeSet::from([number * 86_400]),
            items: BTreeMap::from([(DbKey::new("2589"), Totals(number * 86_400, 1, 12, 10, 40))]),
        }
    }

    fn market(path: &str) -> MarketId {
        MarketId::from_path(path).unwrap()
    }

    fn response(market: MarketId, days: Vec<DayFile>) -> Response {
        Response {
            markets: vec![MarketResponse {
                market,
                days,
                today: Some(Versioned {
                    version: "today-1".to_owned(),
                    file: day(D),
                }),
                latest: Some(Versioned {
                    version: "latest-1".to_owned(),
                    file: Latest {
                        at: D * 86_400,
                        prices: BTreeMap::from([(DbKey::new("2589"), 10)]),
                    },
                }),
            }],
            regions: vec![RegionResponse {
                region: Region::Us,
                sales: Versioned {
                    version: "sales-1".to_owned(),
                    file: Sales {
                        at: Timestamp::new(1).unwrap(),
                        items: BTreeMap::new(),
                    },
                },
            }],
            more: false,
        }
    }

    #[test]
    fn stored_files_are_what_the_next_sync_says_it_holds() {
        let dir = temp::Dir::new("cache-store");
        let cache = Cache::in_directory(dir.path().to_path_buf());
        let horde = market("us/pvp/horde");

        let empty = cache.market_request(horde);
        assert_eq!(
            (empty.days.len(), empty.today_version, empty.latest_version),
            (0, None, None)
        );

        cache
            .store(&response(horde, vec![day(D - 1), day(D - 2)]))
            .unwrap();
        let held = cache.market_request(horde);
        assert_eq!(held.days, BTreeSet::from([D - 2, D - 1]));
        assert_eq!(held.today_version.as_deref(), Some("today-1"));
        assert_eq!(held.latest_version.as_deref(), Some("latest-1"));
        assert_eq!(
            cache.region_request(Region::Us).sales_version.as_deref(),
            Some("sales-1")
        );

        let mut import = ImportMarket::default();
        cache
            .add_to_import(horde, &mut import, &BTreeSet::new())
            .unwrap();
        assert_eq!(
            import.items[&DbKey::new("2589")]
                .days
                .keys()
                .collect::<Vec<_>>(),
            vec![&(D - 2), &(D - 1), &D]
        );
        assert_eq!(import.buyouts.map(|latest| latest.at), Some(D * 86_400));
    }

    #[test]
    fn pruning_drops_days_the_worker_dropped_and_markets_no_longer_synced() {
        let dir = temp::Dir::new("cache-prune");
        let cache = Cache::in_directory(dir.path().to_path_buf());
        let horde = market("us/pvp/horde");
        let alliance = market("us/pvp/alliance");
        cache
            .store(&response(horde, vec![day(D - 15), day(D - 14)]))
            .unwrap();
        cache.store(&response(alliance, vec![day(D - 1)])).unwrap();

        cache.prune(&BTreeSet::from([horde]), D);

        assert_eq!(cache.market_request(horde).days, BTreeSet::from([D - 14]));
        assert_eq!(cache.market_request(alliance).days, BTreeSet::new());
        assert_eq!(cache.market_request(alliance).today_version, None);
    }

    #[test]
    fn an_unreadable_file_is_deleted_so_the_next_sync_downloads_it_again() {
        let dir = temp::Dir::new("cache-heal");
        let cache = Cache::in_directory(dir.path().to_path_buf());
        let horde = market("us/pvp/horde");
        cache.store(&response(horde, vec![day(D - 1)])).unwrap();
        let path = dir
            .path()
            .join("markets/us_pvp_horde/days")
            .join(format!("{}.json", D - 1));
        std::fs::write(&path, b"{not json").unwrap();

        assert!(
            cache
                .add_to_import(horde, &mut ImportMarket::default(), &BTreeSet::new())
                .is_err()
        );
        assert_eq!(cache.market_request(horde).days, BTreeSet::new());
    }
}
