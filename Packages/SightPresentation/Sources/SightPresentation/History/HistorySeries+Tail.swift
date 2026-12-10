// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The sampler's tail as steps: as it was read at 1 h, in the range's buckets at longer ranges.
extension HistorySeries {
    /// The sampler's readings from a time to now as they were read, with the gaps that break them. A gap that started
    /// at or before the reading before it was ended by that reading (architecture §6.3), and breaks nothing. Two
    /// readings further apart than twice the slowest interval, with no gap between them, did not follow one another:
    /// nothing was read between them, and the line breaks there (ruling C2), with an unknown point halfway.
    static func rawSteps(
        of tail: HistoryTail,
        unit: VitalUnit,
        from start: Date,
        now: Date
    ) -> (steps: [HistoryStep], gaps: [ObservationGap]) {
        let points = tail.series.points.filter { $0.time >= start && $0.time <= now }
        let gaps = tail.series.gaps.filter { $0.from <= now && $0.to > start }.compactMap {
            ObservationGap(from: max($0.from, start), to: $0.to, reason: $0.reason)
        }
        var steps: [HistoryStep] = []
        var last: Date?
        var index = gaps.startIndex
        for point in points {
            while index < gaps.endIndex, let ended = last, gaps[index].from <= ended {
                index += 1
            }
            var broken = false
            while index < gaps.endIndex, gaps[index].from < point.time {
                steps.append(.missing(DateInterval(start: gaps[index].from, end: point.time)))
                index += 1
                broken = true
            }
            if !broken, let last, point.time.timeIntervalSince(last) >= 2 * tail.quietInterval {
                let halfway = last.addingTimeInterval(point.time.timeIntervalSince(last) / 2)
                steps.append(.unknown(.notReported, at: halfway, span: DateInterval(start: last, end: point.time)))
            }
            steps.append(.reading(point, unit: unit))
            last = point.time
        }
        for gap in gaps[index...] where last.map({ gap.from > $0 }) ?? true {
            steps.append(.missing(DateInterval(start: gap.from, end: max(gap.from, min(gap.to, now)))))
        }
        return (steps, gaps)
    }

    /// The sampler's tail in buckets from a bucket boundary to now, then what keeps the newest bucket from being held
    /// to now, in every case (ruling C1): a newest reading that gave nothing or cannot be right, and a gap still open.
    static func bucketSteps(
        of tail: HistoryTail,
        unit: VitalUnit,
        from start: Date,
        resolution: HistoryResolution,
        now: Date
    ) -> (steps: [HistoryStep], gaps: [ObservationGap]) {
        var steps = TailBuckets.steps(of: tail, unit: unit, from: start, resolution: resolution, now: now)
        let placed = steps.last { $0.point != nil }?.point?.time
        if let current = tail.series.current(at: now), HistoryStep.reading(current, unit: unit).kind == .unknown,
           placed.map({ current.time > $0 }) ?? true
        {
            steps.append(.unknown(.notReported, at: current.time, span: DateInterval(start: current.time, duration: 0)))
        }
        guard let open = tail.series.openGap(at: now) else { return (steps, []) }
        steps.append(.missing(DateInterval(start: open.from, end: max(open.from, min(open.to, now)))))
        return (steps, [open])
    }
}
