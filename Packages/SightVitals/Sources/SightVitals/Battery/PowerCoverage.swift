// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which power metrics a Mac can give, worked out from one read of its power sources.
enum PowerCoverage {
    /// The metrics every Mac gives: its supply, Low Power Mode, and the charge of any UPS. Reported on their own when
    /// the first request for capabilities could not look (it was cancelled, or a read ahead of it was stuck), so the
    /// next read decides.
    static let promised: [MetricName: Coverage] = [
        PowerMetric.supply: .exact,
        PowerMetric.lowPowerMode: .exact,
        PowerMetric.upsCharge: .sampled,
    ]

    /// The coverage of each metric for a Mac whose power sources look like this.
    ///
    /// Every Mac reports its supply and Low Power Mode. The adapter's rating is covered on a Mac with a battery, which
    /// runs from an adapter, or one that has an adapter connected when asked; a desktop has neither. The power drawn is
    /// covered where the battery's registry entry publishes it. A UPS comes and goes, so its charge is sampled.
    static func coverage(of snapshot: PowerSourcesSnapshot) -> [MetricName: Coverage] {
        var coverage = promised
        if snapshot.battery != nil || snapshot.adapter != nil {
            coverage[PowerMetric.adapterRating] = .exact
        }
        if snapshot.batteryRegistry?.systemLoadMilliwatts != nil {
            coverage[PowerMetric.draw] = .exact
        }
        return coverage
    }
}
