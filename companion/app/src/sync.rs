use std::{
    collections::BTreeSet,
    path::{Path, PathBuf},
    thread,
    time::Duration,
};

use arbitrage_shared::{
    ItemId, MarketId, Region,
    sync::{Request, Response},
};
use chrono::{DateTime, Utc};
use ureq::Agent;

use crate::{
    cache::Cache,
    import::Import,
    saved_variables::{self, PlayedMarket},
    sign_in,
};

/// A response holds about 8 MB of files, and one larger file can come alone.
const RESPONSE_LIMIT: u64 = 32 * 1024 * 1024;
/// A first sync of every market takes about a hundred rounds.
const MAX_ROUNDS: usize = 256;
/// Markets played this recently are synced.
const RECENT_PLAY_SECONDS: u64 = 7 * 86_400;
const DAY_SECONDS: u64 = 86_400;
/// How long to wait when the Worker says the account has synced too often this minute.
const RATE_LIMITED_WAIT: Duration = Duration::from_mins(1);

/// Why a sync failed, and whether trying again later could help.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SyncError {
    pub message: String,
    /// Only a lost connection, a worker fault, or an unreadable cache file can pass on its own.
    /// Anything else waits for new data, signing in, or an update, each of which starts a sync
    /// anyway.
    pub retry: bool,
}

impl From<String> for SyncError {
    fn from(message: String) -> Self {
        Self {
            message,
            retry: false,
        }
    }
}

/// Returns when the import was published, for the tray's last sync time.
pub fn run(
    agent: &Agent,
    worker_url: &str,
    session: &sign_in::Session,
    account_id: &str,
    path: &Path,
    roots: &[PathBuf],
) -> Result<DateTime<Utc>, SyncError> {
    let cache = Cache::for_account(account_id);
    run_with_cache(agent, worker_url, session, &cache, path, roots)
}

fn run_with_cache(
    agent: &Agent,
    worker_url: &str,
    session: &sign_in::Session,
    cache: &Cache,
    path: &Path,
    roots: &[PathBuf],
) -> Result<DateTime<Utc>, SyncError> {
    let saved = saved_variables::load(path).map_err(|error| error.to_string())?;
    let now = u64::try_from(Utc::now().timestamp()).unwrap_or_default();
    let markets = played_markets(&saved.markets, now);
    let ids: BTreeSet<MarketId> = markets.iter().map(|&(id, _)| id).collect();
    let regions: BTreeSet<Region> = markets
        .iter()
        .filter_map(|(_, market)| Region::from_number(market.region))
        .collect();
    cache.prune(&ids, now / DAY_SECONDS);

    for _ in 0..MAX_ROUNDS {
        let request = Request {
            markets: ids.iter().map(|&id| cache.market_request(id)).collect(),
            regions: regions
                .iter()
                .map(|&region| cache.region_request(region))
                .collect(),
        };
        let text = match post_json(agent, worker_url, session, request.to_json()) {
            Ok(text) => text,
            Err(Failure::Status(429)) => {
                thread::sleep(RATE_LIMITED_WAIT);
                continue;
            }
            Err(failure) => return Err(failure.into()),
        };
        let response = serde_json::from_str::<Response>(&text)
            .map_err(|_| "The worker returned prices the addon cannot store.".to_owned())?;
        cache
            .store(&response)
            .map_err(|_| "Could not update the local sync cache.".to_owned())?;
        if response.more {
            continue;
        }

        let import =
            build_import(cache, &markets, &regions, &saved.grey_items).map_err(|_| SyncError {
                message: "Could not read the local sync cache.".to_owned(),
                retry: true,
            })?;
        saved_variables::publish_import(path, &import, roots).map_err(|error| error.to_string())?;
        return Ok(Utc::now());
    }

    Err("The worker did not finish syncing.".to_owned().into())
}

/// The markets played in the last week that have prices to sync, with the names the addon saves
/// them by.
fn played_markets(markets: &[PlayedMarket], now: u64) -> Vec<(MarketId, &PlayedMarket)> {
    markets
        .iter()
        .filter(|market| {
            market
                .last_played
                .is_some_and(|at| at.get() + RECENT_PLAY_SECONDS >= now)
        })
        .filter_map(|market| {
            MarketId::from_addon(market.region, &market.realm, market.faction)
                .map(|id| (id, market))
        })
        .collect()
}

fn build_import(
    cache: &Cache,
    markets: &[(MarketId, &PlayedMarket)],
    regions: &BTreeSet<Region>,
    grey: &BTreeSet<ItemId>,
) -> std::io::Result<Import> {
    let mut import = Import::default();
    for &(id, market) in markets {
        let target = import.market_mut(market.region, &market.realm, market.faction);
        cache.add_to_import(id, target, grey)?;
    }
    for &region in regions {
        if let Some(sales) = cache.sales(region)? {
            import.regions.insert(region as u32, sales);
        }
    }
    Ok(import)
}

/// How a request to the worker failed.
#[derive(Debug)]
enum Failure {
    Status(u16),
    Unreachable,
}

impl From<Failure> for SyncError {
    fn from(failure: Failure) -> Self {
        let (message, retry) = match failure {
            Failure::Status(401) => ("Sign in again.".to_owned(), false),
            Failure::Status(409) => ("Sign in before syncing.".to_owned(), false),
            Failure::Status(422) => ("Update Arbitrage Companion to sync.".to_owned(), false),
            Failure::Status(400) => ("The worker could not read the sync.".to_owned(), false),
            Failure::Status(other) => (format!("The worker returned HTTP {other}."), other >= 500),
            Failure::Unreachable => ("Could not reach the worker.".to_owned(), true),
        };
        Self { message, retry }
    }
}

fn post_json(
    agent: &Agent,
    worker_url: &str,
    session: &sign_in::Session,
    body: String,
) -> Result<String, Failure> {
    let mut response = agent
        .post(sign_in::endpoint(worker_url, &session.sync_path()))
        .header("authorization", &session.authorization())
        .header("content-type", "application/json")
        .send(body)
        .map_err(|error| match error {
            // ureq reports 4xx and 5xx as errors, so those must stay distinct from a lost
            // connection.
            ureq::Error::StatusCode(status) => Failure::Status(status),
            _ => Failure::Unreachable,
        })?;
    response
        .body_mut()
        .with_config()
        .limit(RESPONSE_LIMIT)
        .read_to_string()
        // A body cut off mid-download is a lost connection like any other.
        .map_err(|_| Failure::Unreachable)
}

#[cfg(test)]
mod tests {
    use std::{
        collections::BTreeMap,
        fs,
        io::{BufRead, BufReader, Read, Write},
        net::TcpListener,
        sync::{Arc, Mutex},
        thread,
        time::Duration,
    };

    use arbitrage_shared::{
        DayFile, DbKey, Faction, Latest, MarketId, Region, Sales, Timestamp,
        sync::{MarketResponse, RegionResponse, Request, Response, Versioned},
    };
    use chrono::Utc;
    use ureq::Agent;

    use super::{Failure, SyncError, played_markets, run_with_cache};
    use crate::{
        cache::{Cache, tests::day},
        saved_variables::{PlayedMarket, temp},
        sign_in,
    };

    #[test]
    fn only_failures_that_can_pass_on_their_own_are_retried() {
        for (failure, message, retry) in [
            (
                Failure::Status(400),
                "The worker could not read the sync.",
                false,
            ),
            (Failure::Status(401), "Sign in again.", false),
            (Failure::Status(409), "Sign in before syncing.", false),
            (
                Failure::Status(422),
                "Update Arbitrage Companion to sync.",
                false,
            ),
            (Failure::Status(503), "The worker returned HTTP 503.", true),
            (Failure::Unreachable, "Could not reach the worker.", true),
        ] {
            assert_eq!(
                SyncError::from(failure),
                SyncError {
                    message: message.to_owned(),
                    retry,
                }
            );
        }
    }

    #[test]
    fn markets_played_in_the_last_week_are_synced_if_they_have_prices() {
        let now = 1_800_000_000;
        let played = |realm: &str, faction, ago: Option<u64>| PlayedMarket {
            region: 1,
            realm: realm.to_owned(),
            faction,
            last_played: ago.and_then(|ago| Timestamp::new(now - ago)),
        };
        let markets = [
            played("PvP", Faction::Horde, Some(7 * 86_400)),
            played("PvP", Faction::Alliance, Some(7 * 86_400 + 1)),
            played("Normal", Faction::Horde, None),
            played("Hardcore", Faction::Horde, Some(0)),
            played("Normal", Faction::Neutral, Some(0)),
        ];

        assert_eq!(
            played_markets(&markets, now)
                .into_iter()
                .map(|(id, _)| id.to_string())
                .collect::<Vec<_>>(),
            vec!["us/pvp/horde"]
        );
    }

    /// Answers like the Worker: the first round has room for today and one day, the next for
    /// the rest, and after that nothing has changed.
    fn worker_response(request: &Request, today: u64) -> Response {
        let held = &request.markets[0];
        let mut days: Vec<DayFile> = (today - 2..today)
            .rev()
            .filter(|day| !held.days.contains(day))
            .map(day)
            .collect();
        let more = held.today_version.is_none() && days.len() > 1;
        days.truncate(if more { 1 } else { days.len() });
        Response {
            markets: vec![MarketResponse {
                market: held.market,
                days,
                today: held.today_version.is_none().then(|| Versioned {
                    version: "today-1".to_owned(),
                    file: day(today),
                }),
                latest: held.latest_version.is_none().then(|| Versioned {
                    version: "latest-1".to_owned(),
                    file: Latest {
                        at: today * 86_400,
                        prices: BTreeMap::from([(DbKey::new("2589"), 9)]),
                    },
                }),
            }],
            regions: request
                .regions
                .iter()
                .filter(|held| held.sales_version.is_none())
                .map(|held| RegionResponse {
                    region: held.region,
                    sales: Versioned {
                        version: "sales-1".to_owned(),
                        file: Sales {
                            at: Timestamp::new(1).unwrap(),
                            items: BTreeMap::from([(
                                arbitrage_shared::ItemId::new(2589).unwrap(),
                                [1_250, 412, 3_500],
                            )]),
                        },
                    },
                })
                .collect(),
            more,
        }
    }

    fn read_body(stream: &std::net::TcpStream) -> String {
        let mut reader = BufReader::new(stream.try_clone().unwrap());
        let mut content_length = 0;
        loop {
            let mut line = String::new();
            reader.read_line(&mut line).unwrap();
            if line == "\r\n" || line.is_empty() {
                break;
            }
            if let Some((name, value)) = line.split_once(':')
                && name.eq_ignore_ascii_case("content-length")
            {
                content_length = value.trim().parse().unwrap();
            }
        }
        let mut body = vec![0; content_length];
        reader.read_exact(&mut body).unwrap();
        String::from_utf8(body).unwrap()
    }

    #[test]
    fn a_first_sync_pages_until_done_then_publishes_and_a_second_asks_with_what_it_holds() {
        let root = temp::Dir::new("sync-e2e");
        let now = u64::try_from(Utc::now().timestamp()).unwrap();
        let today = now / 86_400;
        let saved_variables = root
            .path()
            .join("WTF/Account/ACCT/SavedVariables/Arbitrage.lua");
        fs::create_dir_all(saved_variables.parent().unwrap()).unwrap();
        fs::write(
            &saved_variables,
            format!(
                "ARBITRAGE_DATABASE = {{\n[\"__version\"] = 3,\n[\"meta\"] = {{\n}},\n[\"realms\"] = {{\n[\"PvP\"] = {{\n[\"region\"] = 1,\n[\"markets\"] = {{\n[\"Horde\"] = {{\n[\"meta\"] = {{\n[\"lastPlayed\"] = {now},\n}},\n}},\n}},\n}},\n}},\n}}\nARBITRAGE_GREY_ITEMS = {{\n[3300] = true,\n}}\n"
            ),
        )
        .unwrap();
        let addon = root.path().join("Interface/AddOns/Arbitrage");
        fs::create_dir_all(&addon).unwrap();
        fs::write(addon.join("Arbitrage.toc"), b"## Interface: 16001\n").unwrap();

        let requests: Arc<Mutex<Vec<Request>>> = Arc::default();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let worker_url = format!("http://{}", listener.local_addr().unwrap());
        let recorded = Arc::clone(&requests);
        let server = thread::spawn(move || {
            for _ in 0..3 {
                let (mut stream, _) = listener.accept().unwrap();
                let request = Request::from_json(&read_body(&stream)).unwrap();
                let body = serde_json::to_string(&worker_response(&request, today)).unwrap();
                recorded.lock().unwrap().push(request);
                write!(
                    stream,
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                )
                .unwrap();
            }
        });

        let cache = Cache::in_directory(root.path().join("cache"));
        let session =
            sign_in::decode_session(r#"{"attempt_id":"attempt-1","tray_secret":"secret-1"}"#)
                .unwrap();
        let agent = Agent::new_with_config(
            Agent::config_builder()
                .timeout_global(Some(Duration::from_secs(5)))
                .build(),
        );
        run_with_cache(&agent, &worker_url, &session, &cache, &saved_variables, &[])
            .expect("the first sync should finish in two rounds");
        run_with_cache(&agent, &worker_url, &session, &cache, &saved_variables, &[])
            .expect("the second sync should finish in one round");
        server.join().unwrap();

        let requests = requests.lock().unwrap();
        let horde = MarketId::from_path("us/pvp/horde").unwrap();
        let held: Vec<_> = requests
            .iter()
            .map(|request| (request.markets[0].market, request.markets[0].days.len()))
            .collect();
        assert_eq!(held, vec![(horde, 0), (horde, 1), (horde, 2)]);
        assert_eq!(
            requests[2].markets[0].today_version.as_deref(),
            Some("today-1")
        );
        assert_eq!(
            requests[2].regions[0].sales_version.as_deref(),
            Some("sales-1")
        );
        assert_eq!(requests[2].regions[0].region, Region::Us);

        let import = fs::read_to_string(
            root.path()
                .join("Interface/AddOns/Arbitrage_Data/Database.lua"),
        )
        .unwrap();
        assert!(import.contains("[\"__version\"] = 6,"));
        assert!(import.contains(&format!("t[\"2589\"] = {{{},", today * 86_400)));
        assert!(import.contains("t[2589] = {1250,0.412,3.5}"));
    }
}
