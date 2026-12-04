// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// What the store needs from the sampler that the framework does not offer yet, with the store's fallback for each.
///
/// Two changes were asked of M1-20 (docs/engineering/store.md §9). When each lands, its function here becomes the
/// one line noted on it, and nothing else in the store changes.
enum ProviderSeam {
    /// The metrics of a source that have points in the last hour.
    ///
    /// Fallback: the metrics of the source's newest sample, and the ones the store saw in the last hour. It misses a
    /// metric that appeared and went away between two pulls. After M1-20 adds `VitalsProvider.metrics(of:)`:
    /// `await provider.metrics(of: source)`.
    static func metrics(
        of source: MetricSourceID,
        in provider: any VitalsProvider,
        alsoSeen seen: some Sequence<MetricID>
    ) async -> Set<MetricID> {
        var metrics = Set(seen)
        if let sample = await provider.latestSample(of: source) {
            metrics.formUnion(sample.readings.keys)
        }
        return metrics
    }

    /// A gap as the store keeps it: from where the sampler says it starts to the source's next point after it.
    ///
    /// Today a failed read or one skipped slot gives a gap of zero length, and a run of skipped slots one interval
    /// short. Ending a gap at the source's next point makes it cover the time it stands for. When there is no next
    /// point yet the gap is kept as it is and grows at a later pull. After M1-20 makes gaps cover their slots: `gap`.
    static func covering(_ gap: ObservationGap, nextPoints: [Date]) -> ObservationGap {
        guard let next = nextPoints.first(where: { $0 > gap.from && $0 >= gap.to }) else { return gap }
        return ObservationGap(from: gap.from, to: max(gap.to, next), reason: gap.reason)
    }
}
