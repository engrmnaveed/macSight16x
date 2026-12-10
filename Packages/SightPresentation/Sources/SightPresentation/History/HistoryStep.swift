// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI

/// One step of a chart's history, in time order: a bucket of the store's or of the sampler's tail, one of the
/// sampler's readings, or one of its gaps.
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

    /// The stretch it stands for: a bucket, a reading's moment, or a gap until the reading that ended it.
    let span: DateInterval

    /// Its point, if it has one: a gap and a bucket in which no read was due have none.
    let point: VitalPoint?

    /// A bucket with known readings, drawn at a time inside it.
    static func known(_ value: Double, at time: Date, span: DateInterval) -> HistoryStep {
        HistoryStep(kind: .known, span: span, point: VitalPoint(time: time, reading: .known(value)))
    }

    /// A bucket with nothing known, marked at a time inside it.
    static func unknown(_ reason: UnknownReason, at time: Date, span: DateInterval) -> HistoryStep {
        HistoryStep(kind: .unknown, span: span, point: VitalPoint(time: time, reading: .unknown(reason)))
    }

    /// A bucket in which no read was due.
    static func quiet(_ span: DateInterval) -> HistoryStep {
        HistoryStep(kind: .quiet, span: span, point: nil)
    }

    /// One of the sampler's readings, as it is: known when it is a finite number.
    static func reading(_ point: VitalPoint) -> HistoryStep {
        let isKnown = if case let .known(value) = point.reading {
            value.isFinite
        } else {
            false
        }
        return HistoryStep(
            kind: isKnown ? .known : .unknown,
            span: DateInterval(start: point.time, duration: 0),
            point: point
        )
    }

    /// A stretch in which nothing was read and that has no point of its own: a gap, or the time between the store's
    /// last bucket and the sampler's first reading.
    static func missing(_ span: DateInterval) -> HistoryStep {
        HistoryStep(kind: .unknown, span: span, point: nil)
    }

    /// Whether the step holds a record: something read, or no read due.
    var isRecorded: Bool {
        kind != .unknown
    }
}

extension HistoryStep {
    /// The breaks in a line of steps, inside a window: each stretch of unknown steps between the first recorded step
    /// and the next known one, or until now when none follows. Before the first recorded step nothing is a break:
    /// that is where the record begins.
    static func breaks(in steps: [HistoryStep], window: DateInterval) -> [DateInterval] {
        var breaks: [DateInterval] = []
        var open: (start: Date, end: Date)?
        for step in steps.drop(while: { !$0.isRecorded }) {
            switch step.kind {
            case .known:
                if let started = open {
                    breaks.append(DateInterval(start: started.start, end: max(started.start, step.span.start)))
                    open = nil
                }
            case .unknown:
                open = (open?.start ?? step.span.start, max(open?.end ?? step.span.end, step.span.end))
            case .quiet:
                continue
            }
        }
        if let open {
            breaks.append(DateInterval(start: open.start, end: max(open.start, min(open.end, window.end))))
        }
        return merged(breaks.compactMap { clip($0, to: window) })
    }

    /// The part of a stretch inside a window, or `nil` when none of it, or only a moment, is inside.
    private static func clip(_ span: DateInterval, to window: DateInterval) -> DateInterval? {
        let start = max(span.start, window.start)
        let end = min(span.end, window.end)
        return end > start ? DateInterval(start: start, end: end) : nil
    }

    /// Stretches in time order with those that touch or overlap made one.
    private static func merged(_ spans: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for span in spans.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, span.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, span.end))
            } else {
                result.append(span)
            }
        }
        return result
    }
}
