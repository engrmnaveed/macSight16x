// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The sampler's tail as steps: as it was read at 1 h, in the range's buckets at longer ranges.
extension HistorySeries {
    /// The sampler's readings from a time to now as they were read, with the gaps that break them. A gap that started
    /// at or before the reading before it was ended by that reading (architecture §6.3), and breaks nothing. Two
    /// readings twice the slowest interval apart or more, with no gap between them, did not follow one another:
    /// nothing was read between them, and the line breaks there (ruling C2), with an unknown point halfway. The
    /// stretch from the newest reading to now is judged the same way (ruling E4).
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
        if let silence = silenceStep(of: tail, unit: unit, now: now) {
            steps.append(silence)
        }
        return (steps, gaps)
    }

    /// A break from the newest reading to now for a source that simply stopped (ruling E4), with an unknown point
    /// halfway, as between two readings, so nothing is held across it. Only after a known reading: one that gave
    /// nothing has opened a break already.
    static func silenceStep(of tail: HistoryTail, unit: VitalUnit, now: Date) -> HistoryStep? {
        guard let silence = tail.silence(at: now), let last = tail.series.current(at: now),
              HistoryStep.reading(last, unit: unit).kind == .known
        else { return nil }
        return .unknown(.notReported, at: silence.start.addingTimeInterval(silence.duration / 2), span: silence)
    }

    /// The sampler's tail in buckets from a bucket boundary to now, then what keeps the newest bucket from being held
    /// to now, in every case (ruling C1): a newest reading that gave nothing or cannot be right, and a gap still open.
    /// When the newest reading is held instead, it follows its bucket as a point of its own (ruling E2), so the value
    /// held to now is the reading's, never the bucket's mean; a bucket whose mean is that value is the point itself.
    static func bucketSteps(
        of tail: HistoryTail,
        unit: VitalUnit,
        from start: Date,
        resolution: HistoryResolution,
        now: Date
    ) -> (steps: [HistoryStep], gaps: [ObservationGap]) {
        var steps = TailBuckets.steps(of: tail, unit: unit, from: start, resolution: resolution, now: now)
        let newest = steps.last { $0.point != nil }
        let open = tail.series.openGap(at: now)
        if let current = tail.series.current(at: now) {
            let reading = HistoryStep.reading(current, unit: unit)
            if reading.kind == .unknown, newest?.point.map({ current.time > $0.time }) ?? true {
                steps.append(.unknown(.notReported, at: current.time, span: reading.span))
            } else if reading.kind == .known, open == nil, tail.series.isRecent(current, at: now),
                      let newest, newest.kind == .known, newest.point?.time == current.time,
                      let value = Self.value(of: reading.point, unit: unit),
                      Self.value(of: newest.point, unit: unit) != value
            {
                steps.append(.known(value, at: current.time, span: reading.span))
            }
        }
        if let silence = silenceStep(of: tail, unit: unit, now: now) {
            steps.append(silence)
        }
        guard let open else { return (steps, []) }
        steps.append(.missing(DateInterval(start: open.from, end: max(open.from, min(open.to, now)))))
        return (steps, [open])
    }

    /// A point's value as a chart draws it in a unit, or `nil` when it has none.
    static func value(of point: VitalPoint?, unit: VitalUnit) -> Double? {
        guard case let .known(value)? = point?.reading else { return nil }
        return unit.value(of: value)
    }
}
