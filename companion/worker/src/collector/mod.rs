//! Collects Blizzard's hourly auction house snapshots and TSM's region sales into R2:
//! every document as received, and each market's prices in the files the companion will sync.

mod fetch;
pub mod houses;
pub mod market_files;
mod market_value;
mod pricing;
mod storage;

use std::{cell::Cell, collections::BTreeMap};

use arbitrage_shared::{DbKey, MarketId, Region};
use worker::{
    Bucket, Date, DurableObject, Env, Error, Request, Response, Result, State, Storage,
    durable_object,
};

use self::{
    fetch::Fetched,
    houses::{Document, House},
    pricing::{Priced, Snapshot},
};
use crate::{auth::battlenet::HttpBattleNetClient, tsm};

/// Every ten minutes. Blizzard publishes each region's houses once an hour, at its own minute.
pub const CRON: &str = "*/10 * * * *";
const BINDING: &str = "COLLECTOR";
pub const BUCKET: &str = "DATA";
/// Comma-separated region slugs to collect, or every region when unset.
const REGIONS_VAR: &str = "COLLECTOR_REGIONS";
/// A house's commodities are written with its auctions, so older ones belong to an earlier snapshot.
const PAIR_SECONDS: u64 = 5 * 60;
/// How long a snapshot waits for its commodities before it's priced with the ones before.
const COMMODITIES_WAIT_SECONDS: u64 = 30 * 60;

pub async fn run_scheduled(env: &Env) -> Result<()> {
    env.durable_object(BINDING)?
        .id_from_name("collector")?
        .get_stub()?
        .fetch_with_str("https://collector/")
        .await?;
    Ok(())
}

/// One collector per environment, so polls never overlap.
///
/// Its storage keeps each Blizzard URL's last archived `Last-Modified` and each TSM URL's `ETag`,
/// each under its URL.
#[durable_object]
pub struct Collector {
    state: State,
    env: Env,
    running: Cell<bool>,
}

impl DurableObject for Collector {
    fn new(state: State, env: Env) -> Self {
        Self {
            state,
            env,
            running: Cell::new(false),
        }
    }

    async fn fetch(&self, _request: Request) -> Result<Response> {
        if self.running.replace(true) {
            worker::console_log!("Collector poll skipped: another poll is running");
            return Response::ok("already running");
        }
        let outcome = self.poll().await;
        self.running.set(false);
        outcome?;
        Response::ok("ok")
    }
}

impl Collector {
    async fn poll(&self) -> Result<()> {
        let list = self
            .env
            .var(REGIONS_VAR)
            .ok()
            .map(|value| value.to_string());
        let regions = houses::configured(list.as_deref());
        let bucket = self.env.bucket(BUCKET)?;
        let storage = self.state.storage();

        // A poll makes dozens of requests, so a token of its own costs one more.
        match HttpBattleNetClient::from_env(&self.env)?
            .client_credentials_async()
            .await
        {
            Ok(tokens) => collect_auctions(&bucket, &storage, &regions, &tokens.access_token).await,
            Err(error) => {
                worker::console_error!("Battle.net refused the Collector a token: {error:?}");
            }
        }
        collect_sales(&bucket, &storage, &regions).await;
        Ok(())
    }
}

#[derive(Default)]
struct Tally {
    collected: u32,
    unchanged: u32,
    waiting: u32,
    failed: u32,
}

enum Outcome {
    Unchanged,
    Collected,
    /// The auctions changed but the commodities haven't yet.
    Waiting,
    /// Blizzard rejected the token or rate limited the Collector, so the poll stops.
    Refused(u16),
}

async fn collect_auctions(bucket: &Bucket, storage: &Storage, regions: &[Region], token: &str) {
    let mut tally = Tally::default();
    'regions: for &region in regions {
        for house in houses::houses(region) {
            match collect_house(bucket, storage, &house, token).await {
                Ok(Outcome::Unchanged) => tally.unchanged += 1,
                Ok(Outcome::Collected) => tally.collected += 1,
                Ok(Outcome::Waiting) => tally.waiting += 1,
                Ok(Outcome::Refused(status)) => {
                    worker::console_error!("Blizzard refused the Collector with HTTP {status}");
                    break 'regions;
                }
                Err(error) => {
                    tally.failed += 1;
                    worker::console_error!(
                        "Collector failed on {} house {}: {error}",
                        house.region,
                        house.id
                    );
                }
            }
        }
    }
    worker::console_log!(
        "Collector: {} snapshots collected, {} unchanged, {} waiting for commodities, {} failed",
        tally.collected,
        tally.unchanged,
        tally.waiting,
        tally.failed
    );
}

/// Archives a house's new snapshot and, for a market the addon prices, adds it to the market's
/// files. A snapshot is its auctions and commodities together, so it's committed only once both
/// have been read; anything that fails before then is retried next poll.
async fn collect_house(
    bucket: &Bucket,
    storage: &Storage,
    house: &House,
    token: &str,
) -> Result<Outcome> {
    let authorization = format!("Bearer {token}");
    let auctions_url = house.url(Document::Auctions);
    let known: Option<String> = storage.get(&auctions_url).await?;
    let mut headers = vec![("Authorization", authorization.as_str())];
    if let Some(last_modified) = &known {
        headers.push(("If-Modified-Since", last_modified.as_str()));
    }
    let auctions = fetch::get(&auctions_url, &headers).await?;
    if let Some(outcome) = early_outcome(&auctions)? {
        return Ok(outcome);
    }
    let (auctions_modified, at) = modified(&auctions)?;
    let body = auctions.body().await?;
    storage::archive(bucket, house.archive_key(Document::Auctions, at), &body).await?;
    let mut snapshot = Snapshot::default();
    if house.market.is_some() {
        snapshot.read(&fetch::bytes(&body))?;
    }
    drop(body);

    let commodities_url = house.url(Document::Commodities);
    let commodities = fetch::get(
        &commodities_url,
        &[("Authorization", authorization.as_str())],
    )
    .await?;
    if let Some(outcome) = early_outcome(&commodities)? {
        return Ok(outcome);
    }
    let (commodities_modified, commodities_at) = modified(&commodities)?;
    if commodities_at + PAIR_SECONDS < at && now() < at + COMMODITIES_WAIT_SECONDS {
        return Ok(Outcome::Waiting);
    }
    let body = commodities.body().await?;
    let archived: Option<String> = storage.get(&commodities_url).await?;
    if archived.as_ref() != Some(&commodities_modified) {
        storage::archive(
            bucket,
            house.archive_key(Document::Commodities, commodities_at),
            &body,
        )
        .await?;
    }
    if let Some(market) = house.market {
        snapshot.read(&fetch::bytes(&body))?;
        drop(body);
        add_to_market(bucket, market, at, &snapshot.price()).await?;
    }

    storage.put(&auctions_url, &auctions_modified).await?;
    storage.put(&commodities_url, &commodities_modified).await?;
    Ok(Outcome::Collected)
}

/// How a Blizzard response that has nothing new to read ends the house.
fn early_outcome(response: &Fetched) -> Result<Option<Outcome>> {
    match response.status {
        200 => Ok(None),
        304 => Ok(Some(Outcome::Unchanged)),
        status @ (401 | 429) => Ok(Some(Outcome::Refused(status))),
        status => Err(Error::RustError(format!("HTTP {status}"))),
    }
}

/// A document's `Last-Modified`, as sent and as a Unix time.
fn modified(response: &Fetched) -> Result<(String, u64)> {
    let header = response
        .last_modified
        .clone()
        .ok_or_else(|| Error::RustError("a document had no Last-Modified".to_owned()))?;
    let at = chrono::DateTime::parse_from_rfc2822(&header)
        .ok()
        .and_then(|date| u64::try_from(date.timestamp()).ok())
        .ok_or_else(|| Error::RustError(format!("Last-Modified {header} isn't a date")))?;
    Ok((header, at))
}

async fn add_to_market(
    bucket: &Bucket,
    market: MarketId,
    at: u64,
    prices: &BTreeMap<DbKey, Priced>,
) -> Result<()> {
    let today_key = houses::today_key(market);
    let today = storage::read_json(bucket, &today_key).await?;
    let Some(update) = market_files::add_snapshot(today, at, prices) else {
        worker::console_warn!("Collector skipped a snapshot from before {today_key}");
        return Ok(());
    };

    // Each file is whole on its own, so a retry after any failure rewrites the same contents.
    if let Some(finished) = &update.finished {
        storage::write_json(bucket, houses::day_key(market, finished.day), finished).await?;
    }
    for day in update.expired {
        bucket.delete(houses::day_key(market, day)).await?;
    }
    storage::write_json(bucket, today_key, &update.today).await?;
    if let Some(latest) = &update.latest {
        storage::write_json(bucket, houses::latest_key(market), latest).await?;
    }
    Ok(())
}

async fn collect_sales(bucket: &Bucket, storage: &Storage, regions: &[Region]) {
    for &region in regions {
        if let Err(error) = collect_region_sales(bucket, storage, region).await {
            worker::console_error!("Collector failed on {region} sales: {error}");
        }
    }
}

/// Archives a region's new TSM sales file and replaces its sales. TSM answers an unchanged file
/// with a 304, so it's checked every poll.
async fn collect_region_sales(bucket: &Bucket, storage: &Storage, region: Region) -> Result<()> {
    let url = houses::sales_url(region);
    let known: Option<String> = storage.get(&url).await?;
    let headers: Vec<(&str, &str)> = known
        .as_deref()
        .map(|etag| ("If-None-Match", etag))
        .into_iter()
        .collect();
    let response = fetch::get(&url, &headers).await?;
    match response.status {
        200 => {}
        304 => return Ok(()),
        status => return Err(Error::RustError(format!("HTTP {status}"))),
    }

    let etag = response.etag.clone();
    let body = response.body().await?;
    let csv = String::from_utf8(fetch::bytes(&body))
        .map_err(|_| Error::RustError("the sales file isn't UTF-8".to_owned()))?;
    let sales = tsm::sales::parse(&csv)
        .map_err(|error| Error::RustError(format!("the sales file didn't parse: {error:?}")))?;
    if let Some(sales) = sales {
        let key = houses::sales_archive_key(region, sales.at.get());
        storage::archive(bucket, key, &body).await?;
        storage::write_json(bucket, houses::sales_key(region), &sales).await?;
    }
    if let Some(etag) = etag {
        storage.put(&url, etag).await?;
    }
    Ok(())
}

pub fn now() -> u64 {
    Date::now().as_millis() / 1_000
}
