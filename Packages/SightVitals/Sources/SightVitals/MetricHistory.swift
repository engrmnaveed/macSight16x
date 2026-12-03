// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The last hour of every metric and of every source's gaps, in memory.
///
/// A point is kept while it is newer than an hour before the newest point recorded. A metric that stops appearing is
/// dropped once its newest point is that old; the check runs at most once a minute.
struct MetricHistory: Sendable {
    /// How far back the history reaches.
    static let span: TimeInterval = 3600

    /// How often metrics that stopped appearing are looked for.
    static let sweepInterval: TimeInterval = 60

    /// The most gaps kept per source. Gaps that follow one another merge, so this is rarely reached.
    static let gapLimit = 3600

    private var rings: [MetricID: MetricRing] = [:]
    private var gapsBySource: [MetricSourceID: SourceGaps] = [:]
    private var lastSweep: Date?

    /// The metrics that have points.
    var metrics: Set<MetricID> {
        Set(rings.keys)
    }

    /// Adds each reading of a sample to its metric's ring, and closes the source's open gap.
    mutating func record(_ sample: MetricSample) {
        let cutoff = sample.time.addingTimeInterval(-Self.span)
        for (metric, reading) in sample.readings {
            rings[metric, default: MetricRing()].append(MetricPoint(time: sample.time, value: reading))
            rings[metric]?.removePoints(through: cutoff)
        }
        gapsBySource[sample.source]?.isOpen = false
        if lastSweep.map({ sample.time.timeIntervalSince($0) >= Self.sweepInterval }) ?? true {
            sweep(through: cutoff)
            lastSweep = sample.time
        }
    }

    /// Adds a gap for a source, merged into the last one if it has the same reason and no sample came between.
    mutating func record(_ gap: ObservationGap, of source: MetricSourceID) {
        gapsBySource[source, default: SourceGaps()].add(gap)
    }

    /// The newest point of a metric, or `nil` when it has none.
    func latest(of metric: MetricID) -> MetricPoint? {
        rings[metric]?.latest
    }

    /// A metric's points at or after a date, oldest first.
    func points(of metric: MetricID, since date: Date) -> [MetricPoint] {
        rings[metric]?.points(since: date) ?? []
    }

    /// A metric's newest points, at most `limit` of them, oldest first.
    func points(of metric: MetricID, last limit: Int) -> [MetricPoint] {
        rings[metric]?.points(last: limit) ?? []
    }

    /// A source's gaps that end at or after a date, oldest first.
    func gaps(of source: MetricSourceID, since date: Date) -> [ObservationGap] {
        gapsBySource[source]?.gaps.filter { $0.to >= date } ?? []
    }

    private mutating func sweep(through cutoff: Date) {
        for metric in Array(rings.keys) {
            rings[metric]?.removePoints(through: cutoff)
            if rings[metric]?.isEmpty == true {
                rings[metric] = nil
            }
        }
        for source in Array(gapsBySource.keys) {
            gapsBySource[source]?.gaps.removeAll { $0.to <= cutoff }
            if gapsBySource[source]?.gaps.isEmpty == true {
                gapsBySource[source] = nil
            }
        }
    }
}

/// One source's gaps, oldest first.
private struct SourceGaps: Sendable {
    var gaps: [ObservationGap] = []
    /// Whether the last thing recorded for the source was a gap, so a new gap with the same reason extends it.
    var isOpen = false

    mutating func add(_ gap: ObservationGap) {
        if isOpen, let last = gaps.last, last.reason == gap.reason {
            gaps[gaps.count - 1] = ObservationGap(from: last.from, to: max(last.to, gap.to), reason: gap.reason)
        } else {
            gaps.append(gap)
            if gaps.count > MetricHistory.gapLimit {
                gaps.removeFirst()
            }
        }
        isOpen = true
    }
}
