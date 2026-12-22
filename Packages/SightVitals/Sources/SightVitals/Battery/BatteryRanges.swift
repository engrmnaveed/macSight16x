// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The figures a battery and the Mac on it can have. One outside its range is not reported, and never cut to fit: the
/// registry keys are not documented, so a figure that cannot be right means a key now counts in another unit or says
/// something else, and a number near a bound would look true. docs/engineering/vitals/battery.md §3 gives the reasons
/// in full.
enum BatteryRanges {
    /// The full charge capacity as a share of the design capacity. A new battery holds a little more than it was made
    /// for, not a fifth more; one that holds less than a fifth hardly runs a Mac. The upper bound is six times the
    /// lower, so a true share is never in range once one of its two figures changes unit by ten times or more.
    static let maximumCapacity = 0.2 ... 1.2

    /// Volts. A laptop's battery is two to four lithium cells in a row, each from 2.5 volts, empty, to 4.5, full.
    static let voltage = 5.0 ... 18.0

    /// Charge cycles. None for a new battery; at most ten times the 1,000 Apple lists for its laptops, which is more
    /// than 27 years of a whole cycle a day.
    static let cycles = 0 ... 10000

    /// Watts the whole Mac draws. An awake Mac draws more than the lower bound, and a figure given in watts rather than
    /// milliwatts falls below it. The upper bound is where the formatters stop.
    static let draw = 0.2 ..< SightFormatter.powerLimit
}
