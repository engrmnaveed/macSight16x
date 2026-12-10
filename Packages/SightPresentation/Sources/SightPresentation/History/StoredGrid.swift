// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The store's answer laid on the range's own grid of buckets (ruling C8), so what a chart draws does not depend on
/// how the store, or a fixture, gave its buckets.
///
/// - A grid bucket the store gave nothing for is unknown, so the line breaks there, never joins across it.
/// - Two buckets with the same start are one bucket when they say the same; when they disagree the chart cannot tell
///   which is right, and the bucket is unknown. So their order changes nothing.
/// - A bucket that does not start on the grid is not used.
/// - A summary is known only when its average, its lowest and its highest are values that can be right in the unit
///   (`VitalUnit.value(of:)`): a bucket whose readings included one that cannot be right has it averaged in, and the
///   store cannot take it out, so the bucket is unknown (ruling C6).
struct StoredGrid {
    /// What one bucket holds, as a chart reads it.
    enum Content: Equatable {
        case known(Double)
        case quiet
        case unknown(UnknownReason)
    }

    /// How long each bucket is.
    let resolution: HistoryResolution

    /// The grid's buckets, from the one before the window to the one that holds now.
    let starts: [Date]

    /// How far the store has recorded.
    let recordedThrough: Date?

    /// What each bucket of `starts` holds, in the same order.
    private let contents: [Content]

    /// The store's history on the grid that covers from `earliest` to now, in a unit.
    init(_ history: RecordedHistory, earliest: Date, now: Date, unit: VitalUnit) {
        let starts = history.resolution.bucketStarts(covering: DateInterval(start: earliest, end: max(earliest, now)))
        // The store's buckets in order of start, walked beside the grid: no hashing, and the same answer whatever
        // order they came in, since buckets with one start are compared, not picked.
        let buckets = history.buckets.sorted { $0.start < $1.start }
        var contents: [Content] = []
        contents.reserveCapacity(starts.count)
        var index = buckets.startIndex
        for start in starts {
            while index < buckets.endIndex, buckets[index].start < start {
                index += 1
            }
            var found: Content?
            var disagree = false
            while index < buckets.endIndex, buckets[index].start == start {
                let content = Self.content(buckets[index].content, unit: unit)
                disagree = disagree || found.map { $0 != content } ?? false
                found = found ?? content
                index += 1
            }
            contents.append(disagree ? .unknown(.notReported) : found ?? .unknown(.notReported))
        }
        resolution = history.resolution
        recordedThrough = history.recordedThrough
        self.starts = starts
        self.contents = contents
    }

    /// Whether the store recorded a bucket of the grid whole and knows its value: its record reaches the bucket's end.
    func knowsWhole(_ start: Date) -> Bool {
        guard let recordedThrough, start.addingTimeInterval(resolution.interval) <= recordedThrough
        else { return false }
        return knows(start)
    }

    /// Whether the store knows a bucket of the grid's value, recorded whole or in part.
    func knows(_ start: Date) -> Bool {
        guard let first = starts.first else { return false }
        let position = (start.timeIntervalSince(first) / resolution.interval).rounded()
        guard position >= 0, position < Double(starts.count), starts[Int(position)] == start else { return false }
        if case .known = contents[Int(position)] {
            return true
        }
        return false
    }

    /// The grid's buckets that end by a time and start by now, as steps. A bucket is drawn at its midpoint, no later
    /// than now; one still being recorded no later than where the store's record ends.
    func steps(until end: Date, now: Date) -> [HistoryStep] {
        let length = resolution.interval
        return zip(starts, contents).compactMap { start, content in
            let span = DateInterval(start: start, duration: length)
            guard span.end <= end, start <= now else { return nil }
            var time = min(start.addingTimeInterval(length / 2), now)
            if let recordedThrough, span.end > recordedThrough {
                time = max(start, min(time, recordedThrough))
            }
            switch content {
            case let .known(value): return .known(value, at: time, span: span)
            case .quiet: return .quiet(span)
            case let .unknown(reason): return .unknown(reason, at: time, span: span)
            }
        }
    }

    /// A stored bucket's content as a chart reads it, in a unit.
    private static func content(_ content: HistoryBucket.Content, unit: VitalUnit) -> Content {
        switch content {
        case let .summary(summary):
            guard let average = unit.value(of: summary.average),
                  unit.value(of: summary.minimum) != nil,
                  unit.value(of: summary.maximum) != nil
            else { return .unknown(.notReported) }
            return .known(average)
        case .noReadDue:
            return .quiet
        case let .unknown(reason):
            return .unknown(reason)
        }
    }
}
