// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI

/// One step of a chart's history, in time order: a bucket of the store's or of the sampler's tail, one of the
/// sampler's readings, or a stretch in which nothing was read.
struct HistoryStep: Equatable {
    /// What a step says.
    enum Kind: Equatable {
        /// Something known was read: the line is drawn through its point.
        case known
        /// Nothing known was read: the line breaks at its point, or at its gap.
        case unknown
        /// No read was due: no point, and the line joins across.
        case quiet
    }

    /// What it says.
    let kind: Kind

    /// The stretch it stands for: a bucket, a reading's moment, or a stretch until the reading that ended it.
    let span: DateInterval

    /// Where its record begins: a bucket's start, or the first known reading in a bucket of the sampler's. A break
    /// before it ends there.
    let recordStart: Date

    /// Its point, if it has one: a gap and a bucket in which no read was due have none.
    let point: VitalPoint?

    /// A bucket with known readings, drawn at a time inside it, whose record begins at its start unless given.
    static func known(_ value: Double, at time: Date, span: DateInterval, recordStart: Date? = nil) -> HistoryStep {
        HistoryStep(
            kind: .known,
            span: span,
            recordStart: recordStart ?? span.start,
            point: VitalPoint(time: time, reading: .known(value))
        )
    }

    /// A bucket or a stretch with nothing known, marked at a time inside it so the line breaks there.
    static func unknown(_ reason: UnknownReason, at time: Date, span: DateInterval) -> HistoryStep {
        HistoryStep(
            kind: .unknown,
            span: span,
            recordStart: span.start,
            point: VitalPoint(time: time, reading: .unknown(reason))
        )
    }

    /// A bucket in which no read was due.
    static func quiet(_ span: DateInterval) -> HistoryStep {
        HistoryStep(kind: .quiet, span: span, recordStart: span.start, point: nil)
    }

    /// One of the sampler's readings: known when it is a value that can be right in the unit (`VitalUnit.value(of:)`).
    /// A value that cannot be right is a reading in which nothing known came: its point is unknown, so it is never
    /// drawn and never taken for a value (ruling C6).
    static func reading(_ point: VitalPoint, unit: VitalUnit) -> HistoryStep {
        let isKnown = if case let .known(value) = point.reading {
            unit.value(of: value) != nil
        } else {
            false
        }
        let reading: Observed<Double> = switch point.reading {
        case .known where !isKnown: .unknown(.notReported)
        default: point.reading
        }
        return HistoryStep(
            kind: isKnown ? .known : .unknown,
            span: DateInterval(start: point.time, duration: 0),
            recordStart: point.time,
            point: VitalPoint(time: point.time, reading: reading)
        )
    }

    /// A stretch in which nothing was read that has no point of its own: a gap.
    static func missing(_ span: DateInterval) -> HistoryStep {
        HistoryStep(kind: .unknown, span: span, recordStart: span.start, point: nil)
    }

    /// Whether the step holds a record: something read, or no read due.
    var isRecorded: Bool {
        kind != .unknown
    }

    /// Whether the step lies wholly before a window, so it says nothing about what the window shows (ruling C10): a
    /// bucket that ends at or before its start, or a reading before it.
    func isBefore(_ window: DateInterval) -> Bool {
        span.end < window.start || (span.duration > 0 && span.end <= window.start)
    }

    /// The same step with its point drawn at another time.
    private func drawn(at time: Date) -> HistoryStep {
        HistoryStep(
            kind: kind,
            span: span,
            recordStart: recordStart,
            point: point.map { VitalPoint(time: time, reading: $0.reading) }
        )
    }
}

extension HistoryStep {
    /// Draws each known point where the chart's words agree with it (ruling E3 of the review's second check). A step
    /// that begins the record or ends a break is drawn no earlier than where its record begins, so no point sits
    /// before "since" or inside the break it ends: a bucket of the sampler's first read after its midpoint is drawn at
    /// its first known reading. A step followed by a stretch in which nothing was read that begins inside it is drawn
    /// no later than where that stretch begins, so no point sits inside the break that follows it: the store's bucket
    /// that the sampler's newest reading falls in, when that reading gave nothing or the source stopped. Only a
    /// bucket's point moves, and only within its bucket.
    static func place(_ steps: inout [HistoryStep]) {
        var begun = false
        var inBreak = false
        for index in steps.indices {
            switch steps[index].kind {
            case .known:
                if !begun || inBreak, let time = steps[index].point?.time, time < steps[index].recordStart {
                    steps[index] = steps[index].drawn(at: steps[index].recordStart)
                }
                begun = true
                inBreak = false
            case .unknown:
                inBreak = begun
            case .quiet:
                begun = true
            }
        }
        var limit = Date.distantFuture
        for index in steps.indices.reversed() {
            switch steps[index].kind {
            case .unknown:
                limit = min(limit, steps[index].span.start)
            case .known:
                if let time = steps[index].point?.time, time > limit {
                    steps[index] = steps[index].drawn(at: max(limit, steps[index].recordStart))
                }
            case .quiet:
                continue
            }
        }
    }
}

extension HistoryStep {
    /// The breaks in a line of steps inside a window, and whether the newest goes on until now. A break is each
    /// stretch of unknown steps after the first recorded one; it ends where the next known step's record begins, or
    /// goes on until now when none follows. A step in which no read was due neither starts nor ends one. Before the
    /// first recorded step nothing is a break: that is where the record begins.
    static func breaks(in steps: [HistoryStep], window: DateInterval) -> (breaks: [DateInterval], goesOn: Bool) {
        var breaks: [DateInterval] = []
        var open: Date?
        for step in steps.drop(while: { !$0.isRecorded }) {
            switch step.kind {
            case .known:
                if let start = open {
                    breaks.append(DateInterval(start: start, end: max(start, step.recordStart)))
                    open = nil
                }
            case .unknown:
                open = open ?? step.span.start
            case .quiet:
                continue
            }
        }
        if let open {
            breaks.append(DateInterval(start: open, end: max(open, window.end)))
        }
        let kept = merged(breaks.compactMap { clip($0, to: window) })
        return (kept, open != nil && kept.last?.end == window.end)
    }

    /// The part of a stretch inside a window, or `nil` when none of it, or only a moment, is inside.
    private static func clip(_ span: DateInterval, to window: DateInterval) -> DateInterval? {
        let start = max(span.start, window.start)
        let end = min(span.end, window.end)
        return end > start ? DateInterval(start: start, end: end) : nil
    }

    /// Stretches in time order with those that overlap made one. Two that only touch stay apart: a reading lies where
    /// they meet, and a break never covers a reading.
    private static func merged(_ spans: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start < last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else {
                result.append(span)
            }
        }
        return result
    }
}
