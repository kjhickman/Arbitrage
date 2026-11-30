//! Serves the Collector's files to signed-in companions. A companion says what it holds, and gets
//! each market's changed `latest` and `today`, each region's changed sales, and the finished days
//! it lacks, as many as fit in one response.

use std::collections::BTreeSet;

use arbitrage_shared::{
    RETAINED_DAYS,
    sync::{MarketResponse, RegionResponse, Request, Response, Versioned},
};
use serde_json::value::RawValue;
use worker::{Bucket, Conditional, Env, Result};

use crate::collector::{self, BUCKET, houses, market_files::DAY_SECONDS};

/// The JSON one response holds before it leaves the rest to the next.
const RESPONSE_BYTES: u64 = 8 * 1024 * 1024;
/// How often one account may sync, set in `wrangler.jsonc`.
const LIMITER: &str = "SYNC_LIMITER";

pub async fn sync(env: &Env, account: &str, mut request: Request) -> Result<worker::Response> {
    if !env
        .rate_limiter(LIMITER)?
        .limit(account.to_owned())
        .await?
        .success
    {
        return worker::Response::error("Too Many Requests", 429);
    }
    let bucket = env.bucket(BUCKET)?;
    let today = collector::now() / DAY_SECONDS;
    let mut room = Room::default();

    // A market or region named twice is read once.
    request.markets.sort_by_key(|held| held.market);
    request.markets.dedup_by_key(|held| held.market);
    request.regions.sort_by_key(|held| held.region);
    request.regions.dedup_by_key(|held| held.region);
    // Every market's current prices go before any history.
    let mut responses = Vec::new();
    for held in &request.markets {
        let key = houses::latest_key(held.market);
        responses.push(MarketResponse {
            market: held.market,
            days: Vec::new(),
            today: None,
            latest: read(&bucket, key, held.latest_version.as_deref(), &mut room).await?,
        });
    }
    for (response, held) in responses.iter_mut().zip(&request.markets) {
        let key = houses::today_key(response.market);
        response.today = read(&bucket, key, held.today_version.as_deref(), &mut room).await?;
    }
    let mut sales = Vec::new();
    for held in request.regions {
        let key = houses::sales_key(held.region);
        if let Some(file) = read(&bucket, key, held.sales_version.as_deref(), &mut room).await? {
            sales.push(RegionResponse {
                region: held.region,
                sales: file,
            });
        }
    }
    for (response, held) in responses.iter_mut().zip(&request.markets) {
        for day in missing_days(today, &held.days) {
            let key = houses::day_key(response.market, day);
            // A day collection missed has no file.
            if let Some(file) = read(&bucket, key, None, &mut room).await? {
                response.days.push(file.file);
            }
        }
    }

    worker::Response::from_json(&Response {
        markets: responses,
        regions: sales,
        more: room.full,
    })
}

/// Reads a file, unless it's missing, the companion holds it at version `held`, or the response
/// has no room left for it. The file is sent on as the Collector stored it, since reading it
/// would take far more memory and time than copying it.
async fn read(
    bucket: &Bucket,
    key: String,
    held: Option<&str>,
    room: &mut Room,
) -> Result<Option<Versioned<Box<RawValue>>>> {
    if room.full {
        return Ok(None);
    }
    let Some(object) = bucket
        .get(key)
        .only_if(Conditional {
            etag_does_not_match: held.map(str::to_owned),
            ..Conditional::default()
        })
        .execute()
        .await?
    else {
        return Ok(None);
    };
    // R2 leaves out the body of a file the companion already holds.
    let Some(body) = object.body() else {
        return Ok(None);
    };
    if !room.take(object.size()) {
        return Ok(None);
    }
    Ok(Some(Versioned {
        version: object.etag(),
        file: serde_json::from_slice(&body.bytes().await?)?,
    }))
}

/// The finished days the Collector keeps that the companion lacks, newest first.
fn missing_days(today: u64, held: &BTreeSet<u64>) -> impl Iterator<Item = u64> {
    (today.saturating_sub(RETAINED_DAYS)..today)
        .rev()
        .filter(|day| !held.contains(day))
}

/// What's left of one response. Once a file doesn't fit, the rest wait for the next.
#[derive(Default)]
struct Room {
    used: u64,
    full: bool,
}

impl Room {
    /// Whether a file of `size` bytes fits. One larger than a whole response still goes alone, so
    /// every sync gets somewhere.
    const fn take(&mut self, size: u64) -> bool {
        if self.used > 0 && self.used + size > RESPONSE_BYTES {
            self.full = true;
            return false;
        }
        self.used += size;
        true
    }
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;

    use super::{RESPONSE_BYTES, Room, missing_days};

    #[test]
    fn the_companion_gets_the_kept_days_it_lacks_newest_first() {
        let held = BTreeSet::from([98, 95]);
        assert_eq!(
            missing_days(100, &held).collect::<Vec<_>>(),
            vec![99, 97, 96, 94, 93, 92, 91, 90, 89, 88, 87, 86]
        );
    }

    #[test]
    fn a_response_fills_until_a_file_doesnt_fit() {
        let mut room = Room::default();
        assert!(room.take(RESPONSE_BYTES + 1));
        assert!(!room.full);

        let mut room = Room::default();
        assert!(room.take(RESPONSE_BYTES - 10));
        assert!(room.take(10));
        assert!(!room.take(1));
        assert!(room.full);
    }
}
