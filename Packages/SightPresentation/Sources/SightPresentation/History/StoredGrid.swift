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

    private let contents: [Date: Content]

    /// The store's history on the grid that covers from `earliest` to now, in a unit.
    init(_ history: RecordedHistory, earliest: Date, now: Date, unit: VitalUnit) {
        resolution = history.resolution
        starts = history.resolution.bucketStarts(covering: DateInterval(start: earliest, end: max(earliest, now)))
        recordedThrough = history.recordedThrough
        var contents: [Date: Content] = [:]
        for (start, buckets) in Dictionary(grouping: history.buckets, by: \.start) {
            let read = Set(buckets.map { Self.content($0.content, unit: unit) })
            contents[start] = read.count == 1 ? read.first : .unknown(.notReported)
        }
        self.contents = contents
    }

    /// What a bucket of the grid holds: unknown when the store gave nothing for it.
    func content(at start: Date) -> Content {
        contents[start] ?? .unknown(.notReported)
    }

    /// Whether the store recorded a bucket whole and knows its value: its record reaches the bucket's end.
    func knowsWhole(_ start: Date) -> Bool {
        guard let recordedThrough,
              start.addingTimeInterval(resolution.interval) <= recordedThrough else { return false }
        if case .known = content(at: start) {
            return true
        }
        return false
    }

    /// The grid's buckets that end by a time and start by now, as steps. A bucket is drawn at its midpoint, no later
    /// than now; one still being recorded no later than where the store's record ends.
    func steps(until end: Date, now: Date) -> [HistoryStep] {
        let length = resolution.interval
        return starts.compactMap { start in
            let span = DateInterval(start: start, duration: length)
            guard span.end <= end, start <= now else { return nil }
            var time = min(start.addingTimeInterval(length / 2), now)
            if let recordedThrough, span.end > recordedThrough {
                time = max(start, min(time, recordedThrough))
            }
            switch content(at: start) {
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

extension StoredGrid.Content: Hashable {}
