// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The sampler's hour of each chart line's readings, and each source's gaps, as System's feed keeps them while a page
/// is shown (M1-13 plan §3: the hour is read once, then what is new at each wakeup, not 3,600 points a line a second).
/// Only the shown page's lines are kept and read.
///
/// Points are kept oldest first, from an hour before now. Reading what is new asks for the points at or after the
/// newest one kept, and lets each new point replace those kept at or after its time, as the sampler's ring does
/// (architecture §6.4). The whole hour is read again whenever the charts are worked out, and whenever the sampler no
/// longer holds the newest point kept of a line: the Mac's clock was set back, and the sampler dropped what it held
/// from the time that repeats, or its hour was erased. What else it dropped, a read from the newest kept point cannot
/// see. Gaps are few, and are read whole each time.
struct SystemTails: Sendable {
    /// How far back the sampler holds points, and so how far back a line's tail reaches.
    static let hour: TimeInterval = 3600

    /// The lines kept: the shown page's.
    private(set) var lines: [SystemLine] = []

    /// Each line's points, oldest first.
    private(set) var points: [SystemLine: [MetricPoint]] = [:]

    /// The read immediately before the oldest one left, only when this page saw both together.
    private(set) var preceding: [SystemLine: MetricPoint] = [:]

    /// Each source's gaps that end within the hour, oldest first.
    private(set) var gaps: [MetricSourceID: [ObservationGap]] = [:]

    /// A clock rollback can drop points kept since the last read. In that case read the hour again.
    func read(
        _ lines: [SystemLine],
        from provider: any VitalsProvider,
        now: Date,
        due: Bool
    ) async -> (tails: SystemTails, chartsDue: Bool) {
        if !due, let next = await updated(from: provider, now: now) {
            return (next, false)
        }
        var next = await Self.hour(of: lines, from: provider, now: now)
        if due {
            let since = now.addingTimeInterval(-Self.hour)
            for line in lines {
                guard let first = next.points[line]?.first, let old = points[line],
                      let index = old.firstIndex(of: first) else { continue }
                let previous = index > 0 ? old[index - 1] : preceding[line]
                guard let previous, previous.time >= since,
                      gaps[line.source]?.contains(where: { $0.from <= first.time && $0.to >= previous.time }) != true
                else { continue }
                next.preceding[line] = previous
            }
        }
        return (next, true)
    }

    /// The hour of each of a page's lines, read whole from a provider.
    static func hour(of lines: [SystemLine], from provider: any VitalsProvider, now: Date) async -> SystemTails {
        var tails = SystemTails()
        tails.lines = lines
        let since = now.addingTimeInterval(-hour)
        for line in lines {
            guard !Task.isCancelled else { return tails }
            tails.points[line] = await provider.points(of: line.metric, since: since)
        }
        tails.gaps = await gaps(of: lines, from: provider, since: since)
        return tails
    }

    /// These tails with the points read since the newest of each line, the gaps read again, and what is older than
    /// the hour dropped; or `nil` when the sampler no longer holds the newest point kept of a line, so the hour must be
    /// read again.
    func updated(from provider: any VitalsProvider, now: Date) async -> SystemTails? {
        var next = self
        let since = now.addingTimeInterval(-Self.hour)
        for line in lines {
            guard !Task.isCancelled else { return nil }
            let kept = points[line] ?? []
            let new = await provider.points(of: line.metric, since: kept.last?.time ?? since)
            guard Self.continues(kept, with: new) else {
                return nil
            }
            next.points[line] = Self.merged(kept, new, since: since)
            if let previous = preceding[line], previous.time < since || kept.first != next.points[line]?.first {
                next.preceding[line] = nil
            }
        }
        next.gaps = await Self.gaps(of: lines, from: provider, since: since)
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
    static func merged(_ kept: [MetricPoint], _ new: [MetricPoint], since: Date) -> [MetricPoint] {
        var merged = kept
        if let first = new.first {
            // Searched from the newest end: a new point usually follows every point kept.
            let end = merged.lastIndex { $0.time < first.time }.map { $0 + 1 } ?? merged.startIndex
            merged.removeSubrange(end...)
            merged += new
        }
        let start = merged.firstIndex { $0.time >= since } ?? merged.endIndex
        merged.removeSubrange(..<start)
        return merged
    }

    /// The gaps of the sources of some lines.
    private static func gaps(
        of lines: [SystemLine],
        from provider: any VitalsProvider,
        since: Date
    ) async -> [MetricSourceID: [ObservationGap]] {
        var gaps: [MetricSourceID: [ObservationGap]] = [:]
        for source in Set(lines.map(\.source)) {
            guard !Task.isCancelled else { break }
            gaps[source] = await provider.gaps(of: source, since: since)
        }
        return gaps
    }
}
