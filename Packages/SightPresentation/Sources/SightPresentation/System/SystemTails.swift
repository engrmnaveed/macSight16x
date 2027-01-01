// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The sampler's hour of each chart line's readings, and each source's gaps, as System's feed keeps them while a page
/// is shown (M1-13 plan §3: the hour is read once, then what is new at each wakeup, not 3,600 points a line a second).
/// Only the shown page's lines are kept and read.
///
/// Points are kept oldest first, plus one before the hour for the raw chart. Reading what is new asks from the
/// newest one kept, and lets each new point replace those kept at or after its time, as the sampler's ring does
/// (architecture §6.4). The whole hour is read again whenever the charts are worked out, and whenever the sampler no
/// longer holds the newest point kept of a line: the Mac's clock was set back, and the sampler dropped what it held
/// from the time that repeats, or its hour was erased. What else it dropped, a read from the newest kept point cannot
/// see. Gaps are few, and are read whole each time.
struct SystemTails: Sendable {
    /// The visible hour. Only the raw chart needs the point just before it.
    static let hour: TimeInterval = 3600

    /// The lines kept: the shown page's.
    private(set) var lines: [SystemLine] = []

    /// Each line's points, oldest first.
    private(set) var points: [SystemLine: [MetricPoint]] = [:]

    /// Each source's gaps that end within the hour, oldest first.
    private(set) var gaps: [MetricSourceID: [ObservationGap]] = [:]

    /// A clock rollback can drop points kept since the last read. In that case read the hour again.
    func read(
        _ lines: [SystemLine],
        from provider: any VitalsProvider,
        now: Date,
        due: Bool,
        includingPredecessor: Bool = true
    ) async -> (tails: SystemTails, chartsDue: Bool) {
        if !due, let next = await updated(from: provider, now: now, includingPredecessor: includingPredecessor) {
            return (next, false)
        }
        let next = await Self.hour(of: lines, from: provider, now: now, includingPredecessor: includingPredecessor)
        return (next, true)
    }

    /// The hour of each of a page's lines, read whole from a provider.
    static func hour(
        of lines: [SystemLine],
        from provider: any VitalsProvider,
        now: Date,
        includingPredecessor: Bool = true
    ) async -> SystemTails {
        var tails = SystemTails()
        tails.lines = lines
        let since = now.addingTimeInterval(-hour)
        for line in lines {
            guard !Task.isCancelled else { return tails }
            if includingPredecessor {
                let read = await provider.chartPoints(of: line.metric, startingAt: since)
                tails.points[line] = trimmed(read, since: since, includingPredecessor: true)
            } else {
                tails.points[line] = await provider.points(of: line.metric, since: since)
            }
        }
        tails.gaps = await tails.gaps(from: provider, since: since)
        return tails
    }

    /// These tails with the points read since the newest of each line, the gaps read again, and what is older than
    /// the hour dropped; or `nil` when the sampler no longer holds the newest point kept of a line, so the hour must be
    /// read again.
    func updated(from provider: any VitalsProvider, now: Date, includingPredecessor: Bool) async -> SystemTails? {
        var next = self
        let since = now.addingTimeInterval(-Self.hour)
        for line in lines {
            guard !Task.isCancelled else { return nil }
            let kept = points[line] ?? []
            let new = await provider.points(of: line.metric, since: kept.last?.time ?? since)
            guard Self.continues(kept, with: new) else {
                return nil
            }
            next.points[line] = Self.merged(kept, new, since: since, includingPredecessor: includingPredecessor)
        }
        next.gaps = await next.gaps(from: provider, since: since)
        return next
    }

    /// Whether what the sampler gave from the newest kept point on follows on from what is kept. Asked so, it gives
    /// that point first while it holds it; anything else means that it dropped it, and perhaps what came before it
    /// too.
    static func continues(_ kept: [MetricPoint], with new: [MetricPoint]) -> Bool {
        guard let newest = kept.last else { return true }
        return new.first?.time == newest.time
    }

    /// Kept points with new ones laid over them: each new point replaces those kept at or after its time.
    static func merged(
        _ kept: [MetricPoint], _ new: [MetricPoint], since: Date, includingPredecessor: Bool = false
    ) -> [MetricPoint] {
        var merged = kept
        if let first = new.first {
            // Searched from the newest end: a new point usually follows every point kept.
            let end = merged.lastIndex { $0.time < first.time }.map { $0 + 1 } ?? merged.startIndex
            merged.removeSubrange(end...)
            merged += new
        }
        return trimmed(merged, since: since, includingPredecessor: includingPredecessor)
    }

    /// One earlier point lets the line cross the left edge. It never stands for an otherwise empty hour.
    private static func trimmed(
        _ points: [MetricPoint], since: Date, includingPredecessor: Bool
    ) -> [MetricPoint] {
        guard let first = points.firstIndex(where: { $0.time >= since }) else { return [] }
        let start = includingPredecessor && first > 0 ? first - 1 : first
        return start == 0 ? points : Array(points[start...])
    }

    /// The gaps of the sources of some lines.
    private func gaps(
        from provider: any VitalsProvider,
        since: Date
    ) async -> [MetricSourceID: [ObservationGap]] {
        var gaps: [MetricSourceID: [ObservationGap]] = [:]
        for source in Set(lines.map(\.source)) {
            guard !Task.isCancelled else { break }
            let first = lines.filter { $0.source == source }.compactMap { points[$0]?.first?.time }.min()
            if let first, first < since {
                let read = await provider.chartGaps(of: source, startingAt: since)
                gaps[source] = read.filter { $0.to >= first }
            } else {
                gaps[source] = await provider.gaps(of: source, since: since)
            }
        }
        return gaps
    }
}
