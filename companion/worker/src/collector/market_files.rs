//! Adds each snapshot to its market's files: today's running totals, each finished UTC day's
//! totals, and the newest snapshot's lowest Buyouts.

use std::collections::BTreeMap;

use arbitrage_shared::{DayFile, DbKey, Latest, RETAINED_DAYS};

use super::pricing::Priced;

pub const DAY_SECONDS: u64 = 86_400;

/// A day number, as the addon counts days, as its UTC date.
pub fn iso_date(day: u64) -> String {
    i64::try_from(day.saturating_mul(DAY_SECONDS))
        .ok()
        .and_then(|seconds| chrono::DateTime::from_timestamp(seconds, 0))
        .map_or_else(|| day.to_string(), |time| time.date_naive().to_string())
}

/// The writes one snapshot makes to a market's files.
#[derive(Debug, PartialEq, Eq)]
pub struct Update {
    /// The day the snapshot closed, which moves to its own file.
    pub finished: Option<DayFile>,
    /// Finished days that left the retention window as the day closed, whose files go.
    pub expired: Vec<u64>,
    pub today: DayFile,
    /// Left out when the snapshot is older than the newest one today holds.
    pub latest: Option<Latest>,
}

/// Adds a snapshot taken at `at` to a market's files, closing today first when the snapshot starts
/// a new UTC day. A snapshot from before today's day is too late to add.
pub fn add_snapshot(
    today: Option<DayFile>,
    at: u64,
    snapshot: &BTreeMap<DbKey, Priced>,
) -> Option<Update> {
    let day = at / DAY_SECONDS;
    let (finished, mut today) = match today {
        Some(today) if today.day == day => (None, today),
        Some(today) if today.day > day => return None,
        finished => (
            finished,
            DayFile {
                day,
                ..DayFile::default()
            },
        ),
    };
    let expired = finished.as_ref().map_or_else(Vec::new, |finished| {
        (finished.day.saturating_sub(RETAINED_DAYS)..day.saturating_sub(RETAINED_DAYS)).collect()
    });
    let latest = today
        .snapshots
        .last()
        .is_none_or(|&newest| at >= newest)
        .then(|| Latest {
            at,
            prices: snapshot
                .iter()
                .map(|(key, priced)| (key.clone(), priced.buyout))
                .collect(),
        });
    // A snapshot today already holds was retried, so it counts once.
    if today.snapshots.insert(at) {
        for (key, priced) in snapshot {
            let totals = today.items.entry(key.clone()).or_default();
            totals.0 = totals.0.max(at);
            totals.1 += 1;
            totals.2 += priced.market_value;
            totals.3 += priced.buyout;
            totals.4 += priced.quantity;
        }
    }

    Some(Update {
        finished,
        expired,
        today,
        latest,
    })
}

#[cfg(test)]
mod tests {
    use std::collections::{BTreeMap, BTreeSet};

    use arbitrage_shared::{DayFile, DbKey, Latest, Totals};

    use super::{add_snapshot, iso_date};
    use crate::collector::pricing::Priced;

    const DAY: u64 = 86_400;
    const D: u64 = 20_787;

    fn snapshot(entries: &[(&str, u64, u64, u64)]) -> BTreeMap<DbKey, Priced> {
        entries
            .iter()
            .map(|&(key, market_value, buyout, quantity)| {
                (
                    DbKey::new(key),
                    Priced {
                        market_value,
                        buyout,
                        quantity,
                    },
                )
            })
            .collect()
    }

    fn day_with(day: u64, at: u64) -> DayFile {
        DayFile {
            day,
            snapshots: BTreeSet::from([at]),
            items: BTreeMap::from([(DbKey::new("2589"), Totals(at, 1, 12, 10, 40))]),
        }
    }

    #[test]
    fn a_days_snapshots_add_up_once_each() {
        let first = D * DAY + 3_600;
        let second = D * DAY + 7_200;
        let update = add_snapshot(
            None,
            first,
            &snapshot(&[("2589", 12, 10, 40), ("equip:15653:12720", 9_000, 9_000, 1)]),
        )
        .unwrap();
        let update = add_snapshot(
            Some(update.today),
            second,
            &snapshot(&[("2589", 14, 11, 30)]),
        )
        .unwrap();
        // A retried snapshot changes nothing.
        let update = add_snapshot(
            Some(update.today),
            second,
            &snapshot(&[("2589", 14, 11, 30)]),
        )
        .unwrap();

        assert_eq!(
            update.today,
            DayFile {
                day: D,
                snapshots: BTreeSet::from([first, second]),
                items: BTreeMap::from([
                    (DbKey::new("2589"), Totals(second, 2, 26, 21, 70)),
                    (
                        DbKey::new("equip:15653:12720"),
                        Totals(first, 1, 9_000, 9_000, 1)
                    ),
                ]),
            }
        );
        assert_eq!(update.finished, None);
        assert_eq!(update.expired, Vec::<u64>::new());
        assert_eq!(
            update.latest,
            Some(Latest {
                at: second,
                prices: BTreeMap::from([(DbKey::new("2589"), 11)]),
            })
        );
    }

    #[test]
    fn a_new_days_first_snapshot_closes_today_and_expires_the_day_leaving_the_window() {
        let today = day_with(D, D * DAY + 60);
        let next = (D + 1) * DAY + 120;

        let update = add_snapshot(
            Some(today.clone()),
            next,
            &snapshot(&[("2589", 13, 11, 35)]),
        )
        .unwrap();

        assert_eq!(update.finished, Some(today));
        assert_eq!(update.expired, vec![D - 14]);
        assert_eq!(update.today.day, D + 1);
        assert_eq!(update.today.snapshots, BTreeSet::from([next]));
        assert_eq!(update.latest.map(|latest| latest.at), Some(next));
    }

    #[test]
    fn days_skipped_while_collection_was_down_expire_together() {
        let update = add_snapshot(
            Some(day_with(D, D * DAY + 60)),
            (D + 3) * DAY,
            &BTreeMap::new(),
        )
        .unwrap();

        assert_eq!(update.expired, vec![D - 14, D - 13, D - 12]);
    }

    #[test]
    fn a_snapshot_from_before_today_is_too_late() {
        assert_eq!(
            add_snapshot(Some(day_with(D + 1, 0)), D * DAY, &BTreeMap::new()),
            None
        );
    }

    #[test]
    fn an_older_snapshot_of_the_same_day_keeps_the_newer_buyouts() {
        let update = add_snapshot(
            Some(day_with(D, D * DAY + 7_200)),
            D * DAY + 3_600,
            &snapshot(&[("2589", 12, 10, 40)]),
        )
        .unwrap();

        assert_eq!(update.latest, None);
        assert_eq!(
            update.today.snapshots,
            BTreeSet::from([D * DAY + 3_600, D * DAY + 7_200])
        );
    }

    #[test]
    fn days_are_named_by_their_utc_date() {
        assert_eq!(iso_date(0), "1970-01-01");
        assert_eq!(iso_date(20_770), "2026-11-13");
        assert_eq!(iso_date(D), "2026-11-30");
    }
}
