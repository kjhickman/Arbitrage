use std::{collections::BTreeSet, fmt};

use arbitrage_shared::{Faction, ItemId, Sales, Timestamp};

use super::lua::{Key, Table, Value};
use crate::import::{Import, ImportMarket, ImportRealm};

/// The `ARBITRAGE_DATABASE.__version`s the addon writes. What the companion reads of them, each
/// realm's region and each market's last login, is the same in both.
const DATABASE_VERSIONS: [i64; 2] = [2, 3];
/// The import's `__version`. Version 6 holds the Worker's prices: each item's days, the newest
/// buyouts, and each region's sales with units sold a day.
const IMPORT_VERSION: u32 = 6;
/// What one Lua function may hold before the import starts another: Lua 5.1 stops at 2^18 - 1
/// constants a function, and every number and key written is counted, repeats included.
const CONSTANTS_PER_FILL: usize = 200_000;

/// The saved database is a version the companion can't read, or has none.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UnsupportedVersion(Option<i64>);

impl fmt::Display for UnsupportedVersion {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self.0 {
            Some(version) => write!(formatter, "the saved database is version {version}"),
            None => write!(formatter, "the saved database has no version"),
        }
    }
}

/// A faction market the addon saves, and when a character last logged in to it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlayedMarket {
    /// The number `GetCurrentRegion()` returns.
    pub region: u32,
    pub realm: String,
    pub faction: Faction,
    pub last_played: Option<Timestamp>,
}

/// Reads the markets the addon saves. Their scans and anything else it saves are left unread, and
/// an entry it can't read is skipped, since it only decides which markets to sync.
pub fn decode_markets(value: &Value) -> Result<Vec<PlayedMarket>, UnsupportedVersion> {
    let root = table(Some(value)).ok_or(UnsupportedVersion(None))?;
    match field(root, "__version") {
        Some(Value::Integer(version)) if DATABASE_VERSIONS.contains(version) => {}
        Some(Value::Integer(version)) => return Err(UnsupportedVersion(Some(*version))),
        _ => return Err(UnsupportedVersion(None)),
    }

    let mut markets = Vec::new();
    for (realm_name, realm) in named_tables(field(root, "realms")) {
        let Some(region) = field(realm, "region")
            .and_then(exact)
            .and_then(|region| u32::try_from(region).ok())
        else {
            continue;
        };
        for (faction, market) in named_tables(field(realm, "markets")) {
            let Some(faction) = Faction::from_name(faction) else {
                continue;
            };
            markets.push(PlayedMarket {
                region,
                realm: realm_name.to_owned(),
                faction,
                last_played: table(field(market, "meta"))
                    .and_then(|meta| field(meta, "lastPlayed"))
                    .and_then(exact)
                    .and_then(Timestamp::new),
            });
        }
    }
    Ok(markets)
}

/// Reads `ARBITRAGE_GREY_ITEMS`, the item IDs the addon has seen to be grey. It only trims the
/// import, so anything unreadable is left out rather than failing the sync.
pub fn decode_grey_items(value: &Value) -> BTreeSet<ItemId> {
    let Value::Table(table) = value else {
        return BTreeSet::new();
    };
    table
        .iter()
        .filter(|(_, entry)| matches!(entry, Value::Boolean(true)))
        .filter_map(|(key, _)| match key {
            Key::Integer(id) => u64::try_from(*id).ok().and_then(ItemId::new),
            Key::String(_) => None,
        })
        .collect()
}

fn exact(value: &Value) -> Option<u64> {
    match value {
        Value::Integer(number) => u64::try_from(*number).ok(),
        _ => None,
    }
}

const fn table(value: Option<&Value>) -> Option<&Table> {
    match value {
        Some(Value::Table(table)) => Some(table),
        _ => None,
    }
}

fn field<'a>(table: &'a Table, name: &str) -> Option<&'a Value> {
    table.get(&Key::String(name.as_bytes().to_vec()))
}

/// The entries of a table that are tables under a text key.
fn named_tables(value: Option<&Value>) -> impl Iterator<Item = (&str, &Table)> {
    table(value)
        .into_iter()
        .flatten()
        .filter_map(|(key, value)| match (key, value) {
            (Key::String(name), Value::Table(table)) => Some((str::from_utf8(name).ok()?, table)),
            _ => None,
        })
}

/// Writes the import as the Lua file the addon loads: `ARBITRAGE_IMPORT`, then functions that fill
/// its large tables.
///
/// Per market it holds every snapshot's time, oldest first, and per item a list of
/// numbers: when the item was last seen, then for each day its number followed by that day's
/// market value, buyout, and quantity, each `total * 1024 + count`. Lua 5.1 caps a function at
/// 2^18 - 1 constants, more than a busy market's items hold, so the large tables are written empty
/// and filled afterwards by as many functions as they need.
pub fn encode_import(import: &Import) -> Vec<u8> {
    let mut writer = Writer::default();
    writer.out.extend_from_slice(b"ARBITRAGE_IMPORT = ");
    writer.begin();

    writer.string_key("__version");
    writer.unsigned(u64::from(IMPORT_VERSION));
    writer.end_entry();

    writer.string_key("meta");
    writer.begin();
    writer.end();
    writer.end_entry();

    writer.string_key("realms");
    writer.begin();
    for (name, realm) in &import.realms {
        writer.string_key(name);
        let path = format!("ARBITRAGE_IMPORT[{}]", quoted("realms"));
        write_realm(&mut writer, &format!("{path}[{}]", quoted(name)), realm);
        writer.end_entry();
    }
    writer.end();
    writer.end_entry();

    writer.string_key("regions");
    writer.begin();
    for (&region, sales) in &import.regions {
        writer.integer_key(u64::from(region));
        write_sales(
            &mut writer,
            &format!("ARBITRAGE_IMPORT[{}][{region}]", quoted("regions")),
            sales,
        );
        writer.end_entry();
    }
    writer.end();
    writer.end_entry();

    writer.end();
    writer.out.extend_from_slice(b";\n");
    writer.out.append(&mut writer.fills);
    writer.out
}

fn write_realm(writer: &mut Writer, path: &str, realm: &ImportRealm) {
    writer.begin();

    writer.string_key("region");
    writer.unsigned(u64::from(realm.region));
    writer.end_entry();

    writer.string_key("markets");
    writer.begin();
    for (faction, market) in &realm.markets {
        writer.string_key(faction.name());
        let path = format!("{path}[{}][{}]", quoted("markets"), quoted(faction.name()));
        write_market(writer, &path, market);
        writer.end_entry();
    }
    writer.end();
    writer.end_entry();

    writer.end();
}

fn write_market(writer: &mut Writer, path: &str, market: &ImportMarket) {
    writer.begin();

    writer.string_key("scans");
    writer.begin();
    for &at in &market.snapshots {
        writer.unsigned(at);
        writer.end_entry();
    }
    writer.end();
    writer.end_entry();

    writer.string_key("items");
    writer.fill(
        &format!("{path}[{}]", quoted("items")),
        market.items.iter().map(|(db_key, item)| {
            let mut numbers = vec![item.last_seen];
            for (&day, values) in &item.days {
                numbers.push(day);
                numbers.extend(values);
            }
            (
                quoted(db_key.as_str()),
                lua_list(&numbers),
                numbers.len() + 1,
            )
        }),
    );
    writer.end_entry();

    // The newest snapshot's lowest buyout per key. A key it doesn't list wasn't listed.
    if let Some(latest) = &market.buyouts {
        writer.string_key("buyouts");
        writer.begin();
        writer.string_key("at");
        writer.unsigned(latest.at);
        writer.end_entry();
        writer.string_key("prices");
        writer.fill(
            &format!("{path}[{}][{}]", quoted("buyouts"), quoted("prices")),
            latest
                .prices
                .iter()
                .map(|(db_key, price)| (quoted(db_key.as_str()), price.to_string(), 2)),
        );
        writer.end_entry();
        writer.end();
        writer.end_entry();
    }

    writer.end();
}

/// A region's sales: per item ID its average sale price, sale rate, and units sold a day.
fn write_sales(writer: &mut Writer, path: &str, sales: &Sales) {
    writer.begin();
    writer.string_key("at");
    writer.unsigned(sales.at.get());
    writer.end_entry();
    writer.string_key("items");
    writer.fill(
        &format!("{path}[{}]", quoted("items")),
        sales
            .items
            .iter()
            .map(|(item, &[average_price, sale_rate, sold_per_day])| {
                let value = format!(
                    "{{{average_price},{},{}}}",
                    decimal_thousandths(sale_rate),
                    decimal_thousandths(sold_per_day),
                );
                (item.get().to_string(), value, 4)
            }),
    );
    writer.end_entry();
    writer.end();
}

/// Writes thousandths as the decimal TSM published, such as 887 as `0.887`.
fn decimal_thousandths(value: u64) -> String {
    let whole = value / 1_000;
    let fraction = value % 1_000;
    if fraction == 0 {
        return whole.to_string();
    }
    format!("{whole}.{fraction:03}")
        .trim_end_matches('0')
        .to_owned()
}

fn lua_list(numbers: &[u64]) -> String {
    let mut text = String::from("{");
    for (index, number) in numbers.iter().enumerate() {
        if index > 0 {
            text.push(',');
        }
        text.push_str(&number.to_string());
    }
    text.push('}');
    text
}

fn quoted(text: &str) -> String {
    let mut out = Vec::new();
    write_quoted(&mut out, text.as_bytes());
    String::from_utf8(out).unwrap_or_else(|error| unreachable!("{error}"))
}

#[derive(Default)]
struct Writer {
    out: Vec<u8>,
    /// Statements that fill the large tables, written after `ARBITRAGE_IMPORT`.
    fills: Vec<u8>,
}

impl Writer {
    fn begin(&mut self) {
        self.out.extend_from_slice(b"{\n");
    }

    fn end(&mut self) {
        self.out.push(b'}');
    }

    fn end_entry(&mut self) {
        self.out.extend_from_slice(b",\n");
    }

    fn string_key(&mut self, key: &str) {
        self.out.push(b'[');
        write_quoted(&mut self.out, key.as_bytes());
        self.out.extend_from_slice(b"] = ");
    }

    fn integer_key(&mut self, key: u64) {
        self.out.push(b'[');
        self.unsigned(key);
        self.out.extend_from_slice(b"] = ");
    }

    fn unsigned(&mut self, value: u64) {
        self.out.extend_from_slice(value.to_string().as_bytes());
    }

    /// Writes an empty table, and functions that fill the table at `path` with `entries`, each a
    /// key, its value, and how many constants they hold. A function ends before it would pass
    /// [`CONSTANTS_PER_FILL`].
    fn fill(&mut self, path: &str, entries: impl Iterator<Item = (String, String, usize)>) {
        self.begin();
        self.end();

        let mut constants = 0;
        let mut open = false;
        for (key, value, count) in entries {
            if open && constants + count > CONSTANTS_PER_FILL {
                self.close_fill(path);
                open = false;
            }
            if !open {
                self.fills.extend_from_slice(b"(function(t)\n");
                open = true;
                constants = 0;
            }
            constants += count;
            self.fills.extend_from_slice(b"t[");
            self.fills.extend_from_slice(key.as_bytes());
            self.fills.extend_from_slice(b"] = ");
            self.fills.extend_from_slice(value.as_bytes());
            self.fills.push(b'\n');
        }
        if open {
            self.close_fill(path);
        }
    }

    fn close_fill(&mut self, path: &str) {
        // The semicolon keeps Lua from reading the next line's parenthesis as another call.
        self.fills.extend_from_slice(b"end)(");
        self.fills.extend_from_slice(path.as_bytes());
        self.fills.extend_from_slice(b");\n");
    }
}

fn write_quoted(out: &mut Vec<u8>, text: &[u8]) {
    out.push(b'"');

    for &byte in text {
        match byte {
            b'"' => out.extend_from_slice(b"\\\""),
            b'\\' => out.extend_from_slice(b"\\\\"),
            b'\n' => out.extend_from_slice(b"\\n"),
            b'\r' => out.extend_from_slice(b"\\r"),
            byte if byte < 0x20 || byte == 0x7f => {
                out.extend_from_slice(format!("\\{byte:03}").as_bytes());
            }
            byte => out.push(byte),
        }
    }

    out.push(b'"');
}

#[cfg(test)]
mod tests {
    use std::collections::{BTreeMap, BTreeSet};

    use arbitrage_shared::{DbKey, Faction, ItemId, Latest, Sales, Timestamp};

    use super::{
        CONSTANTS_PER_FILL, PlayedMarket, UnsupportedVersion, Writer, decimal_thousandths,
        decode_grey_items, decode_markets, encode_import,
    };
    use crate::{
        import::{Import, ImportItem, ImportMarket, ImportRealm},
        saved_variables::lua::parse_value,
    };

    fn decode(source: &str) -> Result<Vec<PlayedMarket>, UnsupportedVersion> {
        decode_markets(&parse_value(source.as_bytes()).expect("the source should parse"))
    }

    #[test]
    fn reads_each_markets_region_and_last_login_and_nothing_else() {
        let markets = decode(concat!(
            "{\n[\"__version\"] = 3,\n[\"meta\"] = {\n[\"lastReplicateScan\"] = 1,\n},\n",
            "[\"realms\"] = {\n[\"PvP\"] = {\n[\"region\"] = 1,\n",
            "[\"vendorPrices\"] = {\n},\n[\"markets\"] = {\n",
            "[\"Horde\"] = {\n[\"meta\"] = {\n[\"lastPlayed\"] = 1700000050,\n},\n",
            "[\"scans\"] = {\n[1700000100] = {\n[\"kind\"] = \"full\",\n\"2589\\nbuyouts=5\",\n},\n},\n},\n",
            "[\"Alliance\"] = {\n[\"meta\"] = {\n},\n[\"scans\"] = {\n},\n},\n",
            "},\n},\n},\n}",
        ))
        .expect("the markets should decode");

        assert_eq!(
            markets,
            vec![
                PlayedMarket {
                    region: 1,
                    realm: "PvP".to_owned(),
                    faction: Faction::Alliance,
                    last_played: None,
                },
                PlayedMarket {
                    region: 1,
                    realm: "PvP".to_owned(),
                    faction: Faction::Horde,
                    last_played: Timestamp::new(1_700_000_050),
                },
            ]
        );
    }

    #[test]
    fn rejects_another_version_and_skips_what_it_cant_read() {
        for version in [1, 4] {
            assert_eq!(
                decode(&format!(
                    "{{\n[\"__version\"] = {version},\n[\"realms\"] = {{\n}},\n}}"
                )),
                Err(UnsupportedVersion(Some(version)))
            );
        }
        assert_eq!(
            decode("{\n[\"Test Realm\"] = {\n},\n}"),
            Err(UnsupportedVersion(None))
        );

        let markets = decode(concat!(
            "{\n[\"__version\"] = 3,\n[\"realms\"] = {\n",
            "[\"Normal\"] = {\n[\"markets\"] = {\n[\"Horde\"] = {\n},\n},\n},\n",
            "[\"PvP\"] = {\n[\"region\"] = 1,\n[\"markets\"] = {\n[\"Ogre\"] = {\n},\n",
            "[\"Horde\"] = {\n[\"meta\"] = {\n[\"lastPlayed\"] = 1.5,\n},\n},\n},\n},\n",
            "},\n}",
        ))
        .unwrap();
        assert_eq!(
            markets,
            vec![PlayedMarket {
                region: 1,
                realm: "PvP".to_owned(),
                faction: Faction::Horde,
                last_played: None,
            }]
        );
    }

    #[test]
    fn reads_grey_items_and_skips_anything_else() {
        let value =
            parse_value(b"{\n[3300] = true,\n[3301] = false,\n[\"x\"] = true,\n[-1] = true,\n}")
                .unwrap();

        assert_eq!(
            decode_grey_items(&value),
            BTreeSet::from([ItemId::new(3_300).unwrap()])
        );
        assert!(decode_grey_items(&parse_value(b"\"not a table\"").unwrap()).is_empty());
    }

    #[test]
    fn writes_the_import_with_its_large_tables_filled_after_it() {
        let market = ImportMarket {
            snapshots: BTreeSet::from([1_796_052_374, 1_796_055_975]),
            items: BTreeMap::from([(
                DbKey::new("2589"),
                ImportItem {
                    last_seen: 1_796_055_975,
                    days: BTreeMap::from([(20_787, [26 * 1024 + 2, 21 * 1024 + 2, 70 * 1024 + 2])]),
                },
            )]),
            buyouts: Some(Latest {
                at: 1_796_055_975,
                prices: BTreeMap::from([(DbKey::new("2589"), 11)]),
            }),
        };
        let import = Import {
            realms: BTreeMap::from([(
                "PvP".to_owned(),
                ImportRealm {
                    region: 1,
                    markets: BTreeMap::from([(Faction::Horde, market)]),
                },
            )]),
            regions: BTreeMap::from([(
                1,
                Sales {
                    at: Timestamp::new(1_795_969_130).unwrap(),
                    items: BTreeMap::from([(ItemId::new(785).unwrap(), [40, 887, 1_554_024])]),
                },
            )]),
        };

        assert_eq!(
            String::from_utf8(encode_import(&import)).unwrap(),
            concat!(
                "ARBITRAGE_IMPORT = {\n[\"__version\"] = 6,\n[\"meta\"] = {\n},\n",
                "[\"realms\"] = {\n",
                "[\"PvP\"] = {\n[\"region\"] = 1,\n[\"markets\"] = {\n",
                "[\"Horde\"] = {\n",
                "[\"scans\"] = {\n1796052374,\n1796055975,\n},\n",
                "[\"items\"] = {\n},\n",
                "[\"buyouts\"] = {\n[\"at\"] = 1796055975,\n[\"prices\"] = {\n},\n},\n",
                "},\n},\n},\n},\n",
                "[\"regions\"] = {\n[1] = {\n[\"at\"] = 1795969130,\n[\"items\"] = {\n},\n},\n},\n};\n",
                "(function(t)\nt[\"2589\"] = {1796055975,20787,26626,21506,71682}\n",
                "end)(ARBITRAGE_IMPORT[\"realms\"][\"PvP\"][\"markets\"][\"Horde\"][\"items\"]);\n",
                "(function(t)\nt[\"2589\"] = 11\n",
                "end)(ARBITRAGE_IMPORT[\"realms\"][\"PvP\"][\"markets\"][\"Horde\"][\"buyouts\"][\"prices\"]);\n",
                "(function(t)\nt[785] = {40,0.887,1554.024}\n",
                "end)(ARBITRAGE_IMPORT[\"regions\"][1][\"items\"]);\n",
            )
        );
    }

    #[test]
    fn a_fill_starts_another_function_before_passing_the_constant_cap() {
        let mut writer = Writer::default();
        let half = CONSTANTS_PER_FILL / 2;
        writer.fill(
            "T",
            [("1", half), ("2", half), ("3", 1)]
                .into_iter()
                .map(|(key, count)| (key.to_owned(), "true".to_owned(), count)),
        );

        assert_eq!(
            String::from_utf8(writer.fills).unwrap(),
            "(function(t)\nt[1] = true\nt[2] = true\nend)(T);\n(function(t)\nt[3] = true\nend)(T);\n"
        );
        assert_eq!(writer.out, b"{\n}");
    }

    #[test]
    fn rates_are_written_as_the_decimals_tsm_published() {
        assert_eq!(decimal_thousandths(887), "0.887");
        assert_eq!(decimal_thousandths(20), "0.02");
        assert_eq!(decimal_thousandths(1_554_024), "1554.024");
        assert_eq!(decimal_thousandths(3_000), "3");
        assert_eq!(decimal_thousandths(0), "0");
    }
}
