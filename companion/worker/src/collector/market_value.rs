//! The market value `src/MarketValue.lua` gives an item's listings, so a Blizzard snapshot is priced
//! the way the addon prices a Full Scan. It keeps the addon's floating-point steps, since rounding
//! differently would move values by a copper.

use std::collections::BTreeMap;

const MIN_SCAN_PERCENT: f64 = 0.15;
const MAX_SCAN_PERCENT: f64 = 0.30;
const JUMP_THRESHOLD: f64 = 1.20;
const STDDEV_FACTOR: f64 = 1.5;

/// An item's listings: the quantity listed at each unit price, cheapest first. Every listing has a
/// quantity of at least one, so every listing accepted takes some of it.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct Listings(BTreeMap<u64, u64>);

impl Listings {
    pub fn add(&mut self, price: u64, quantity: u64) {
        *self.0.entry(price).or_default() += quantity;
    }

    pub fn lowest_price(&self) -> Option<u64> {
        self.0.first_key_value().map(|(&price, _)| price)
    }

    pub fn quantity(&self) -> u64 {
        self.0.values().sum()
    }

    /// Takes the cheapest listings, at least 15% and at most 30% of the quantity listed, stopping
    /// early at a price 20% above the one before, then averages those within 1.5 standard
    /// deviations of their mean.
    #[expect(
        clippy::suboptimal_flops,
        reason = "a fused multiply-add rounds differently from the addon's Lua"
    )]
    pub fn market_value(&self) -> Option<u64> {
        let accepted = self.accept_cheapest();
        let (average, total_quantity) = weighted_average(&accepted, None)?;
        let mut variance = 0.0;
        for &(price, quantity) in &accepted {
            let distance = price - average;
            variance += distance * distance * quantity;
        }
        let deviation = (variance / total_quantity).sqrt();

        let (value, _) = weighted_average(&accepted, Some((average, deviation * STDDEV_FACTOR)))?;
        Some(whole((value + 0.5).floor()))
    }

    /// The accepted listings as `(price, quantity)`, where only the last can be cut short.
    fn accept_cheapest(&self) -> Vec<(f64, f64)> {
        let total = float(self.quantity());
        let min_quantity = whole((total * MIN_SCAN_PERCENT).floor()).max(1);
        let max_quantity = whole((total * MAX_SCAN_PERCENT).floor()).max(1);

        let mut accepted = Vec::new();
        let mut taken = 0;
        let mut previous: Option<u64> = None;
        for (&price, &listed) in &self.0 {
            if taken >= min_quantity
                && previous.is_some_and(|previous| float(price) >= float(previous) * JUMP_THRESHOLD)
            {
                break;
            }
            if taken >= max_quantity {
                break;
            }
            let quantity = listed.min(max_quantity - taken);
            accepted.push((float(price), float(quantity)));
            taken += quantity;
            previous = Some(price);
        }
        accepted
    }
}

/// The weighted average of the listings within `distance` of `center`, or of all of them, with
/// the quantity it covers.
#[expect(
    clippy::suboptimal_flops,
    reason = "a fused multiply-add rounds differently from the addon's Lua"
)]
fn weighted_average(listings: &[(f64, f64)], window: Option<(f64, f64)>) -> Option<(f64, f64)> {
    let (mut total_value, mut total_quantity) = (0.0, 0.0);
    for &(price, quantity) in listings {
        if window.is_none_or(|(center, distance)| (price - center).abs() <= distance) {
            total_value += price * quantity;
            total_quantity += quantity;
        }
    }
    (total_quantity > 0.0).then(|| (total_value / total_quantity, total_quantity))
}

#[expect(
    clippy::cast_precision_loss,
    reason = "prices and quantities stay far below 2^53, as they do in the addon's Lua numbers"
)]
const fn float(value: u64) -> f64 {
    value as f64
}

#[expect(
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss,
    reason = "only floors of non-negative prices and quantities, far below 2^53"
)]
const fn whole(value: f64) -> u64 {
    value as u64
}

#[cfg(test)]
mod tests {
    use super::Listings;

    fn listings(auctions: &[(u64, u64)]) -> Listings {
        let mut listings = Listings::default();
        for &(price, quantity) in auctions {
            listings.add(price, quantity);
        }
        listings
    }

    #[test]
    fn values_match_the_addons_market_value_spec() {
        for (auctions, expected) in [
            (&[][..], None),
            (&[(100, 1)][..], Some(100)),
            // Below the jump threshold, up to the quantity cap.
            (&[(100, 1), (119, 9)][..], Some(113)),
            // Stops at the exact jump threshold once past the minimum quantity.
            (&[(100, 1), (120, 9)][..], Some(100)),
            (&[(200, 1), (100, 1)][..], Some(100)),
            // 30 listed: the cap of 9 takes 9 at 100 of the 12 listed there across three auctions.
            (&[(100, 4), (100, 4), (100, 4), (110, 18)][..], Some(100)),
        ] {
            assert_eq!(listings(auctions).market_value(), expected, "{auctions:?}");
        }
    }

    #[test]
    fn counts_units_beside_the_lowest_price() {
        let listed = listings(&[(120, 5), (100, 2), (100, 3), (400, 1)]);

        assert_eq!(listed.lowest_price(), Some(100));
        assert_eq!(listed.quantity(), 11);
        assert_eq!(Listings::default().lowest_price(), None);
    }
}
