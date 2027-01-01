// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The last hour of every metric and source's gaps, plus room for the hour chart's preceding read.
struct MetricHistory: Sendable {
    static let hour: TimeInterval = 3600
    /// A fresh chart needs the read just before its left edge, even after a change of pace. Five minutes
    /// exceeds twice the slowest chart interval (60 seconds) with room for late wakeups and read time.
    static let allowance: TimeInterval = 5 * 60
    static let span = hour + allowance

    /// How often metrics that stopped appearing are looked for.
    static let sweepInterval: TimeInterval = 60

    /// The most gaps kept per source. Gaps that follow one another merge, so this is rarely reached.
    static let gapLimit = 3600

    private var rings: [MetricID: SourceRing] = [:]
    private var gapsBySource: [MetricSourceID: SourceGaps] = [:]
    private var lastSweep: Date?

    /// The metrics that have points.
    var metrics: Set<MetricID> {
        Set(rings.keys)
    }

    /// The metrics of one source that have a point after a cutoff. A metric belongs to the source that first
    /// recorded it, and stays among that source's metrics while it has a point, whether or not it still appears.
    func metrics(of source: MetricSourceID, after cutoff: Date = .distantPast) -> Set<MetricID> {
        var found: Set<MetricID> = []
        for (metric, kept) in rings where kept.source == source {
            if let latest = kept.ring.latest, latest.time > cutoff {
                found.insert(metric)
            }
        }
        return found
    }

    /// Adds each reading of a sample to its metric's ring, and closes the source's open gap.
    mutating func record(_ sample: MetricSample) {
        let cutoff = sample.time.addingTimeInterval(-Self.span)
        for (metric, reading) in sample.readings {
            // The source is noted only when the ring is made, so recording costs no more than before.
            rings[metric, default: SourceRing(source: sample.source)].ring
                .append(MetricPoint(time: sample.time, value: reading))
            rings[metric]?.ring.removePoints(through: cutoff)
        }
        gapsBySource[sample.source]?.isOpen = false
        if lastSweep.map({ sample.time.timeIntervalSince($0) >= Self.sweepInterval }) ?? true {
            sweep(through: cutoff)
            lastSweep = sample.time
        }
    }

    /// Adds a gap for a source, merged into the last one if it has the same reason and nothing came between.
    mutating func record(_ gap: ObservationGap, of source: MetricSourceID) {
        gapsBySource[source, default: SourceGaps()].add(gap)
    }

    /// Ends a source's open gap, so the next gap starts anew: the source stopped being read, and time when it was not
    /// asked is not part of any gap.
    mutating func closeGap(of source: MetricSourceID) {
        gapsBySource[source]?.isOpen = false
    }

    /// The newest point of a metric after a cutoff, or `nil` when it has none.
    func latest(of metric: MetricID, after cutoff: Date = .distantPast) -> MetricPoint? {
        rings[metric]?.ring.latest.flatMap { $0.time > cutoff ? $0 : nil }
    }

    /// A metric's points at or after a date and after a cutoff, oldest first.
    func points(of metric: MetricID, since date: Date, after cutoff: Date = .distantPast) -> [MetricPoint] {
        Array((rings[metric]?.ring.points(since: date) ?? []).drop { $0.time <= cutoff })
    }

    /// A metric's newest points after a cutoff, at most `limit` of them, oldest first.
    func points(of metric: MetricID, last limit: Int, after cutoff: Date = .distantPast) -> [MetricPoint] {
        Array((rings[metric]?.ring.points(last: limit) ?? []).drop { $0.time <= cutoff })
    }

    /// A source's gaps that end at or after a date and after a cutoff, oldest first.
    func gaps(of source: MetricSourceID, since date: Date, after cutoff: Date = .distantPast) -> [ObservationGap] {
        gapsBySource[source]?.gaps.filter { $0.to >= date && $0.to > cutoff } ?? []
    }

    private mutating func sweep(through cutoff: Date) {
        for metric in Array(rings.keys) {
            rings[metric]?.ring.removePoints(through: cutoff)
            if rings[metric]?.ring.isEmpty == true {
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

/// One metric's points, and the source that recorded them.
private struct SourceRing: Sendable {
    let source: MetricSourceID
    var ring = MetricRing()
}

/// One source's gaps, oldest first.
private struct SourceGaps: Sendable {
    var gaps: [ObservationGap] = []
    /// Whether the last thing recorded for the source was a gap, so a new gap with the same reason extends it.
    var isOpen = false

    mutating func add(_ gap: ObservationGap) {
        if isOpen, let last = gaps.last, last.reason == gap.reason {
            // The merged gap starts where the last one did and ends at the later end, so it is never reversed.
            gaps[gaps.count - 1] = ObservationGap(from: last.from, to: max(last.to, gap.to), reason: gap.reason) ?? last
        } else {
            gaps.append(gap)
            if gaps.count > MetricHistory.gapLimit {
                gaps.removeFirst()
            }
        }
        isOpen = true
    }
}
