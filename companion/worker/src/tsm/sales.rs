//! TSM's region-wide sales: what Blizzard's API can't tell, since it lists auctions but
//! never sales.

use std::collections::BTreeMap;

use arbitrage_shared::{ItemId, Timestamp};
use serde::Serialize;

use super::{
    ParseError, REGION_HEADER, is_random_suffix, non_empty_lines, parse_copper, parse_csv_row,
    parse_item_id, parse_non_negative_f64,
};

/// A region's sales, as each item's `[avgSalePrice, saleRate, soldPerDay]`.
///
/// They're the average price it sells for in copper, the share of its auctions that sell, and the
/// units sold a day, both rates in the thousandths TSM publishes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Sales {
    pub at: Timestamp,
    pub items: BTreeMap<ItemId, [u64; 3]>,
}

/// Reads a region `items.csv`, leaving out items nothing is known to sell and gear that rolls
/// random enchants, whose figures blend every enchant.
///
/// # Errors
///
/// Returns [`ParseError`] when the header is unrecognized, a row is malformed or truncated, or
/// timestamps within the file are invalid or inconsistent.
pub fn parse(csv: &str) -> Result<Option<Sales>, ParseError> {
    let mut lines = non_empty_lines(csv);
    let header = lines.next().ok_or(ParseError::Header)?;
    if parse_csv_row(header)?.as_slice() != REGION_HEADER {
        return Err(ParseError::Header);
    }

    let mut at: Option<Timestamp> = None;
    let mut items = BTreeMap::new();
    for line in lines {
        let fields = parse_csv_row(line)?;
        let [
            item_id,
            _name,
            _market_value,
            _historical,
            average_price,
            sale_rate,
            sold_per_day,
            updated_at,
        ] = fields.as_slice()
        else {
            return Err(ParseError::Row);
        };

        let item_id = parse_item_id(item_id).ok_or(ParseError::Row)?;
        let sale = [
            parse_copper(average_price).ok_or(ParseError::Row)?.get(),
            parse_thousandths(sale_rate)?,
            parse_thousandths(sold_per_day)?,
        ];
        let row_time = chrono::DateTime::parse_from_rfc3339(updated_at)
            .ok()
            .and_then(|time| u64::try_from(time.timestamp()).ok())
            .and_then(Timestamp::new)
            .ok_or(ParseError::Timestamp)?;
        if *at.get_or_insert(row_time) != row_time {
            return Err(ParseError::Timestamp);
        }

        if !is_random_suffix(item_id) && sale.iter().any(|&value| value > 0) {
            items.insert(item_id, sale);
        }
    }

    Ok(at.map(|at| Sales { at, items }))
}

/// A rate as the thousandths TSM publishes it to, within what Lua holds exactly.
fn parse_thousandths(text: &str) -> Result<u64, ParseError> {
    let scaled = (parse_non_negative_f64(text).ok_or(ParseError::Row)? * 1_000.0).round();
    if scaled > 9_007_199_254_740_992.0 {
        return Err(ParseError::Row);
    }
    #[expect(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        reason = "checked to be a non-negative whole number within 2^53"
    )]
    Ok(scaled as u64)
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeMap;

    use arbitrage_shared::{ItemId, Timestamp};

    use super::{Sales, parse};
    use crate::tsm::ParseError;

    const HEADER: &str =
        "itemId,name,marketValue,historical,avgSalePrice,saleRate,soldPerDay,updatedAt\n";

    #[test]
    fn keeps_each_items_three_sales_figures() {
        let csv = format!(
            "{HEADER}{}{}{}{}",
            "785,Mageroyal,53,49,40,0.887,1554.024,2026-11-12T08:51:09Z\n",
            "876,\"Worn, Old\",1100,1000,1045,0,0.5,2026-11-12T08:51:09Z\n",
            "900,Nothing,10,10,0,0,0,2026-11-12T08:51:09Z\n",
            // Ribsplitter rolls random enchants.
            "12527,Ribsplitter,52000,50000,52000,0.2,1.5,2026-11-12T08:51:09Z\n",
        );

        assert_eq!(
            parse(&csv),
            Ok(Some(Sales {
                at: Timestamp::new(1_794_473_469).unwrap(),
                items: BTreeMap::from([
                    (ItemId::new(785).unwrap(), [40, 887, 1_554_024]),
                    (ItemId::new(876).unwrap(), [1_045, 0, 500]),
                ]),
            }))
        );
    }

    #[test]
    fn an_empty_file_has_no_sales_and_a_broken_one_fails() {
        assert_eq!(parse(HEADER), Ok(None));
        assert_eq!(parse("itemId,name\n"), Err(ParseError::Header));
        assert_eq!(
            parse(&format!(
                "{HEADER}785,Mageroyal,53,49,40,-1,1,2026-11-12T08:51:09Z\n"
            )),
            Err(ParseError::Row)
        );
        assert_eq!(
            parse(&format!("{HEADER}785,Mageroyal,53,49,40,0.8,1,yesterday\n")),
            Err(ParseError::Timestamp)
        );
        assert_eq!(
            parse(&format!(
                "{HEADER}{}{}",
                "785,Mageroyal,53,49,40,0.8,1,2026-11-12T08:51:09Z\n",
                "786,Other,53,49,40,0.8,1,2026-11-12T09:51:09Z\n"
            )),
            Err(ParseError::Timestamp)
        );
    }

    #[test]
    fn sales_are_written_by_item_id() {
        let sales = Sales {
            at: Timestamp::new(1_794_473_469).unwrap(),
            items: BTreeMap::from([(ItemId::new(785).unwrap(), [40, 887, 1_554_024])]),
        };
        assert_eq!(
            serde_json::to_string(&sales).unwrap(),
            r#"{"at":1794473469,"items":{"785":[40,887,1554024]}}"#
        );
    }
}
