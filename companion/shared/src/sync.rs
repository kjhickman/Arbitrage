//! The sync between the companion and the Worker. The companion says which of each market's files
//! and each region's sales it holds, and the Worker answers with what's missing or changed.
//!
//! A file that changes, such as today's, comes with a version the Worker chose, and the companion
//! sends it back to say which it holds. Finished days never change, so they go by day number.

use std::collections::BTreeSet;

use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::market::{DayFile, Latest, MarketId, Region, Sales};

/// The JSON `schema` of [`Request`].
const SYNC_SCHEMA_VERSION: u32 = 5;

/// Why a request couldn't be read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PayloadError {
    Syntax,
    /// It carries another schema, or none, so the sender speaks another sync.
    UnsupportedSchema(Option<u64>),
    Malformed,
}

pub(crate) fn classify_json_error(error: &serde_json::Error) -> PayloadError {
    if error.is_syntax() || error.is_eof() {
        PayloadError::Syntax
    } else {
        PayloadError::Malformed
    }
}

/// Checks a request's `schema` before anything else, since it decides which reader owns the body.
pub(crate) fn expect_schema(text: &str, version: u32) -> Result<(), PayloadError> {
    #[derive(Deserialize)]
    struct Probe {
        schema: Option<Value>,
    }

    let probe: Probe = serde_json::from_str(text).map_err(|error| classify_json_error(&error))?;
    match probe.schema.as_ref().and_then(Value::as_u64) {
        Some(schema) if schema == u64::from(version) => Ok(()),
        other => Err(PayloadError::UnsupportedSchema(other)),
    }
}

/// Request body for `POST /v1/auth/battlenet/attempts/:id/sync`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Request {
    pub markets: Vec<MarketRequest>,
    pub regions: Vec<RegionRequest>,
}

/// What the companion holds of a market.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct MarketRequest {
    pub market: MarketId,
    /// Its finished days, by day number.
    pub days: BTreeSet<u64>,
    pub today_version: Option<String>,
    pub latest_version: Option<String>,
}

/// What the companion holds of a region.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub struct RegionRequest {
    pub region: Region,
    pub sales_version: Option<String>,
}

/// A request as sent, with its schema.
#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct Wire<M, R> {
    schema: u32,
    markets: M,
    regions: R,
}

impl Request {
    /// # Errors
    ///
    /// Returns [`PayloadError::Syntax`] when `text` is not JSON,
    /// [`PayloadError::UnsupportedSchema`] when it carries another schema, and
    /// [`PayloadError::Malformed`] when it does not match this schema.
    pub fn from_json(text: &str) -> Result<Self, PayloadError> {
        expect_schema(text, SYNC_SCHEMA_VERSION)?;
        let wire: Wire<_, _> =
            serde_json::from_str(text).map_err(|error| classify_json_error(&error))?;
        Ok(Self {
            markets: wire.markets,
            regions: wire.regions,
        })
    }

    #[must_use]
    pub fn to_json(&self) -> String {
        serde_json::to_string(&Wire {
            schema: SYNC_SCHEMA_VERSION,
            markets: &self.markets,
            regions: &self.regions,
        })
        .unwrap_or_else(|error| unreachable!("{error}"))
    }
}

/// Response body for `POST /v1/auth/battlenet/attempts/:id/sync`, listing only what changed.
///
/// The companion reads its files as `D`ays, `L`atest and `S`ales; the Worker sends them on as the
/// JSON it stored, without reading them.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Response<D = DayFile, L = Latest, S = Sales> {
    pub markets: Vec<MarketResponse<D, L>>,
    pub regions: Vec<RegionResponse<S>>,
    /// Whether the Worker left out files it had no room for, so the companion asks again.
    pub more: bool,
}

/// What changed in a market since what the companion holds.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MarketResponse<D = DayFile, L = Latest> {
    pub market: MarketId,
    /// Finished days it lacked, newest first.
    pub days: Vec<D>,
    pub today: Option<Versioned<D>>,
    pub latest: Option<Versioned<L>>,
}

/// A region's sales, when they changed since what the companion holds.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RegionResponse<S = Sales> {
    pub region: Region,
    pub sales: Versioned<S>,
}

/// A file that changes, and the version the companion sends back once it holds it.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Versioned<T> {
    pub version: String,
    pub file: T,
}

#[cfg(test)]
mod tests {
    use std::collections::{BTreeMap, BTreeSet};

    use super::{
        MarketRequest, MarketResponse, PayloadError, RegionRequest, RegionResponse, Request,
        Response, Versioned,
    };
    use crate::{
        database::{DbKey, Timestamp},
        market::{DayFile, Latest, MarketId, Region, Sales},
    };

    #[test]
    fn requests_round_trip_with_their_schema() {
        let request = Request {
            markets: vec![MarketRequest {
                market: MarketId::from_path("us/pvp/horde").unwrap(),
                days: BTreeSet::from([20_785, 20_786]),
                today_version: Some("today-1".to_owned()),
                latest_version: None,
            }],
            regions: vec![RegionRequest {
                region: Region::Us,
                sales_version: Some("sales-1".to_owned()),
            }],
        };

        let json = request.to_json();
        assert_eq!(
            json,
            r#"{"schema":5,"markets":[{"market":"us/pvp/horde","days":[20785,20786],"todayVersion":"today-1","latestVersion":null}],"regions":[{"region":"us","salesVersion":"sales-1"}]}"#
        );
        assert_eq!(Request::from_json(&json), Ok(request));
    }

    #[test]
    fn requests_of_another_schema_or_shape_are_rejected() {
        assert_eq!(
            Request::from_json(r#"{"schema":4,"markets":[],"vendorPrices":[]}"#),
            Err(PayloadError::UnsupportedSchema(Some(4)))
        );
        assert_eq!(
            Request::from_json(r#"{"markets":[],"regions":[]}"#),
            Err(PayloadError::UnsupportedSchema(None))
        );
        assert_eq!(
            Request::from_json(r#"{"schema":5,"markets":[],"regions":[],"extra":1}"#),
            Err(PayloadError::Malformed)
        );
        assert_eq!(
            Request::from_json(
                r#"{"schema":5,"markets":[{"market":"kr/roleplay/horde","days":[],"todayVersion":null,"latestVersion":null}],"regions":[]}"#
            ),
            Err(PayloadError::Malformed)
        );
        assert_eq!(Request::from_json("not json"), Err(PayloadError::Syntax));
    }

    #[test]
    fn responses_round_trip() {
        let response = Response {
            markets: vec![MarketResponse {
                market: MarketId::from_path("us/pvp/horde").unwrap(),
                days: vec![DayFile {
                    day: 20_786,
                    ..DayFile::default()
                }],
                today: None,
                latest: Some(Versioned {
                    version: "latest-2".to_owned(),
                    file: Latest {
                        at: 1_795_996_860,
                        prices: BTreeMap::from([(DbKey::new("2589"), 11)]),
                    },
                }),
            }],
            regions: vec![RegionResponse {
                region: Region::Us,
                sales: Versioned {
                    version: "sales-2".to_owned(),
                    file: Sales {
                        at: Timestamp::new(1_795_969_130).unwrap(),
                        items: BTreeMap::new(),
                    },
                },
            }],
            more: true,
        };

        let json = serde_json::to_string(&response).unwrap();
        assert_eq!(
            json,
            r#"{"markets":[{"market":"us/pvp/horde","days":[{"day":20786,"snapshots":[],"items":{}}],"today":null,"latest":{"version":"latest-2","file":{"at":1795996860,"prices":{"2589":11}}}}],"regions":[{"region":"us","sales":{"version":"sales-2","file":{"at":1795969130,"items":{}}}}],"more":true}"#
        );
        assert_eq!(serde_json::from_str::<Response>(&json).unwrap(), response);
    }
}
