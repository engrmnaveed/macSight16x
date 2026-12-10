// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The series a chart over a range takes, from the metrics store's buckets and the sampler's own recent readings
/// (M1-13 plan §2, §3), with what the chart says about the history it does not draw.
///
/// - **The store's buckets.** A bucket with a summary is a known point at its midpoint, its `average`. A bucket still
///   being recorded is drawn no later than where the store's record ends. An unknown bucket is an unknown point, so the
///   line breaks there. A bucket in which no read was due makes no point, so the line joins across it (store.md §5).
///   The store's gaps are not drawn: the buckets already break the line, and a gap placed beside a bucket's midpoint
///   could be taken as ended by it. They are left for words, which the buckets give too.
/// - **The sampler's tail** covers what the store has not recorded yet: the first minutes after a start, and the
///   minute or two each pull lags. It takes over from the first bucket it covers whole. At 1 h it is drawn as it was
///   read, with its gaps; at longer ranges it is put into the range's buckets as the store would (`TailBuckets`).
/// - **Nothing is dated after now.** Every point is at or before now, and a reading dated after now is left out.
/// - **The hold.** The series has the source's read interval, so its newest point is held to now only while that
///   reading is recent, as a sparkline's is (`VitalSeries.lines(in:as:)`). That point is the sampler's own reading, or
///   the newest bucket of the tail drawn at its newest reading; an open gap or a newest reading that gave nothing is
///   kept, so nothing is held across it.
/// - **Where the record begins.** Buckets before the first one that holds a record are left out, and the note says
///   where the record begins when that is inside the window.
public struct HistorySeries: Sendable, Hashable {
    /// The points and gaps to draw, with the source's read interval.
    public let series: VitalSeries

    /// What the chart says about the history it does not draw.
    public let note: ChartNote

    /// Works out a chart's series over a range that ends now, in a unit, from what the store gave and the sampler's
    /// tail.
    public init(range: ChartRange, now: Date, unit _: VitalUnit, stored: StoredHistory, tail: HistoryTail) {
        let window = range.window(endingAt: now)
        let recorded = stored.recorded
        let resolution = recorded?.resolution ?? Self.resolution(for: range)
        let isRaw = range == .lastHour
        // The tail takes over from the first bucket it covers whole, or with no store from where it begins, and is put
        // into buckets from one bucket before the window at the earliest, so a line still crosses the left edge.
        let earliest = resolution.bucketStart(containing: window.start.addingTimeInterval(-resolution.interval))
        let tailStart = tail.coverageStart(at: now).map { coverage -> Date in
            guard !isRaw else { return coverage }
            let first = recorded == nil
                ? resolution.bucketStart(containing: coverage) : resolution.bucketStart(atOrAfter: coverage)
            return max(first, earliest)
        }
        var steps: [HistoryStep] = []
        var gaps: [ObservationGap] = []
        if let recorded {
            steps += Self.storeSteps(recorded, until: tailStart ?? .distantFuture, now: now)
            if isRaw, let tailStart, resolution.bucketStart(containing: tailStart) < tailStart {
                // After a launch: between the store's last bucket and the sampler's first reading nothing was read.
                let boundary = resolution.bucketStart(containing: tailStart)
                steps.append(.unknown(.notReported, at: boundary, span: DateInterval(start: boundary, end: tailStart)))
            }
        }
        if let tailStart {
            let previous = steps.last { $0.point != nil }?.point?.time
            let part = isRaw
                ? Self.rawSteps(of: tail, from: tailStart, after: previous, now: now)
                : Self.bucketSteps(of: tail, from: tailStart, resolution: resolution, now: now)
            steps += part.steps
            gaps = part.gaps
        }
        // Before the first bucket that holds a record there is nothing to draw: the record begins there.
        let kept = steps.drop { !$0.isRecorded && $0.span.duration > 0 }
        series = VitalSeries(readInterval: tail.series.readInterval, points: kept.compactMap(\.point), gaps: gaps)
        let begins = steps.first(where: \.isRecorded)?.span.start
        let needsStore = !tail.reaches(window.start, at: now)
        note = ChartNote(
            recordedSince: begins.flatMap { $0 > window.start.addingTimeInterval(tail.startTolerance) ? $0 : nil },
            missingHistory: isRaw || !needsStore ? nil : Self.missing(stored),
            breaks: HistoryStep.breaks(in: steps, window: window)
        )
    }

    /// Why history from before the sampler's hour is missing, from what the store gave.
    private static func missing(_ stored: StoredHistory) -> MissingHistory? {
        switch stored {
        case .unavailable: MissingHistory(reason: .notOpen, shown: .lastHour)
        case .readFailed: MissingHistory(reason: .notRead, shown: .lastHour)
        case .notRead, .recorded: nil
        }
    }

    /// The store's buckets that end by a time and start by now, as steps.
    private static func storeSteps(_ history: RecordedHistory, until end: Date, now: Date) -> [HistoryStep] {
        let length = history.resolution.interval
        return history.buckets.sorted { $0.start < $1.start }.compactMap { bucket in
            let span = DateInterval(start: bucket.start, duration: length)
            guard span.end <= end, bucket.start <= now else { return nil }
            var time = min(span.start.addingTimeInterval(length / 2), now)
            if let through = history.recordedThrough, span.end > through {
                // Still being recorded: drawn no later than the store's record reaches.
                time = max(span.start, min(time, through))
            }
            switch bucket.content {
            case let .summary(summary) where summary.average.isFinite:
                return .known(summary.average, at: time, span: span)
            case .summary:
                return .unknown(.notReported, at: time, span: span)
            case .noReadDue:
                return .quiet(span)
            case let .unknown(reason):
                return .unknown(reason, at: time, span: span)
            }
        }
    }

    /// The sampler's readings from a time to now as they were read, with the gaps that break them. A gap that started
    /// at or before the reading before it was ended by that reading (architecture §6.3), and breaks nothing.
    private static func rawSteps(
        of tail: HistoryTail,
        from start: Date,
        after previous: Date?,
        now: Date
    ) -> (steps: [HistoryStep], gaps: [ObservationGap]) {
        let points = tail.series.points.filter { $0.time >= start && $0.time <= now }
        let gaps = tail.series.gaps.filter { $0.from <= now && $0.to > start }.compactMap {
            ObservationGap(from: max($0.from, start), to: $0.to, reason: $0.reason)
        }
        var steps: [HistoryStep] = []
        var last = previous
        var index = gaps.startIndex
        for point in points {
            while index < gaps.endIndex, let ended = last, gaps[index].from <= ended {
                index += 1
            }
            while index < gaps.endIndex, gaps[index].from < point.time {
                steps.append(.missing(DateInterval(start: gaps[index].from, end: point.time)))
                index += 1
            }
            steps.append(.reading(point))
            last = point.time
        }
        for gap in gaps[index...] where last.map({ gap.from > $0 }) ?? true {
            steps.append(.missing(DateInterval(start: gap.from, end: max(gap.from, min(gap.to, now)))))
        }
        return (steps, gaps)
    }

    /// The sampler's tail in buckets from a bucket boundary to now, then what keeps the newest bucket from being held
    /// to now: a newest reading that gave nothing, and a gap still open.
    private static func bucketSteps(
        of tail: HistoryTail,
        from start: Date,
        resolution: HistoryResolution,
        now: Date
    ) -> (steps: [HistoryStep], gaps: [ObservationGap]) {
        var steps = TailBuckets.steps(of: tail, from: start, resolution: resolution, now: now)
        let placed = steps.last { $0.point != nil }?.point?.time
        if let current = tail.series.current(at: now), current.time >= start,
           HistoryStep.reading(current).kind == .unknown, placed.map({ current.time > $0 }) ?? true
        {
            steps.append(.unknown(.notReported, at: current.time, span: DateInterval(start: current.time, duration: 0)))
        }
        guard let open = tail.series.openGap(at: now), open.from >= start else { return (steps, []) }
        steps.append(.missing(DateInterval(start: open.from, end: max(open.from, min(open.to, now)))))
        return (steps, [open])
    }
}
