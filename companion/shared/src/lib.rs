pub mod database;
pub mod import;
pub mod market;
pub mod payload;
pub mod pivot;
pub mod sync;

pub use crate::{
    database::{Copper, Count, Database, DbKey, Faction, ItemId, Market, Realm, Timestamp},
    import::{BuyoutList, DayTotals, Import, ImportItem, ImportMarket, ImportRealm},
    market::{DayFile, Latest, MarketId, RETAINED_DAYS, Region, Ruleset, Sales, Totals},
    payload::{
        BuyoutUpdate, CachedScan, MarketScans, MarketSyncRequest, MarketSyncResponse,
        OwnScanSummary, RegionSales, RegionSyncRequest, Sale, Scan, ScanKind, ScanUploadRequest,
        SyncRequest, SyncResponse, VendorPrices, scan_id,
    },
    pivot::LocalDatabase,
    sync::PayloadError,
};

/// The `SavedVariables` `ARBITRAGE_DATABASE.__version` written by the addon: each market's scans
/// by time, each holding its values as text.
pub const SCHEMA_VERSION: u32 = 3;

/// The older saved database the companion still reads: each item's market values by scan time,
/// with buyouts for the latest scan only.
pub const ITEM_SCHEMA_VERSION: u32 = 2;

/// The import's Lua `__version`. Version 5 holds a list of numbers per item: when it was last
/// seen, then each day's totals of market value, buyout, and quantity.
pub const IMPORT_VERSION: u32 = 5;
