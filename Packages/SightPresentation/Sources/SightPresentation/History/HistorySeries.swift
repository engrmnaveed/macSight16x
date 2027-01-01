// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// The series a chart over a range takes, from the metrics store's buckets and the sampler's own recent readings
/// (M1-13 plan §2, §3, the rulings C1 to C10 of its review, and E1 to E5 of its second check), with what the chart
/// says about the history it does not draw.
///
/// - **The store's buckets**, laid on the range's grid (`StoredGrid`). A bucket with a summary is a known point at its
///   midpoint, its `average`; one still being recorded is drawn no later than where the store's record ends. An
///   unknown bucket, one the store gave nothing for, and one holding a value that cannot be right are unknown points,
///   so the line breaks there. A bucket in which no read was due makes no point, so the line joins across it. The
///   store's gaps are not drawn: the buckets already break the line.
/// - **The sampler's tail is never dropped for a store that has not recorded it** (C1). At longer ranges it takes over
///   from the bucket that holds its first reading or gap, unless the store knows that bucket and recorded it whole,
///   or the sampler read nothing known in it (E1), and is put into the range's buckets as the store would
///   (`TailBuckets`). At 1 h it is drawn as read; a line whose tail reaches the window's start takes nothing from the
///   store (C4). A shorter one joins the store only across consecutive reads seen together by the sampler.
/// - **A line breaks wherever nothing was read** (C2, C6, E4): at a gap, at a reading that gave nothing or cannot be
///   right in the unit, between two readings twice the source's slowest interval apart or more, and from the newest
///   reading to now when that stretch is as long.
/// - **A point agrees with the words** (E3): none is drawn before where its record begins, nor inside a break.
/// - **Nothing is dated after now.** Every point is at or before now, and a reading dated after now is left out.
/// - **The hold.** The newest point is held to now only when it is the sampler's own newest reading, its time and its
///   value (E2), and only while that reading is recent (`VitalSeries.lines(in:as:)`); the series has no read interval
///   otherwise. A gap still open and a newest reading that gave nothing are kept in every range, so nothing is held
///   across them.
/// - **The note** is worked out from the window alone (C10): where the record begins, history that could not be had
///   and what is shown instead (C3), and the breaks, the newest of which may go on until now (C5).
public struct HistorySeries: Sendable, Hashable {
    /// The points and gaps to draw, with the source's read interval when the newest point is the sampler's.
    public let series: VitalSeries

    /// What the chart says about the history it does not draw.
    public let note: ChartNote

    /// Works out a chart's series over a range that ends now, in a unit, from what the store gave and the sampler's
    /// tail.
    public init(range: ChartRange, now: Date, unit: VitalUnit, stored: StoredHistory, tail: HistoryTail) {
        let window = range.window(endingAt: now)
        let isRaw = range == .lastHour
        let reaches = tail.reaches(window.start, at: now)
        let recorded = isRaw && reaches ? nil : stored.recorded
        let resolution = recorded?.resolution ?? Self.resolution(for: range)
        let earliest = resolution.bucketStart(containing: window.start.addingTimeInterval(-resolution.interval))
        let grid = recorded.map { StoredGrid($0, earliest: earliest, now: now, unit: unit) }
        let tailStart = tail.coverageStart(at: now).map { coverage -> Date in
            guard !isRaw else { return coverage }
            let first = resolution.bucketStart(containing: coverage)
            // The store keeps the bucket the sampler's record begins in when it recorded it whole, or when the sampler
            // read nothing known in it (ruling E1): the sampler would draw no value there, and the store has one.
            let span = DateInterval(start: first, duration: resolution.interval)
            let storeKeeps = first < coverage && grid.map { grid in
                grid.knowsWhole(first) || grid.knows(first) && !tail.hasKnownReading(in: span, unit: unit, at: now)
            } == true
            return max(storeKeeps ? span.end : first, earliest)
        }
        var steps = grid?.steps(until: tailStart ?? .distantFuture, now: now) ?? []
        if isRaw, let recorded, let tailStart, let last = steps.last(where: { $0.kind != .quiet }),
           last.kind == .known, let point = last.point, !tail.joins(last, in: recorded, at: tailStart, unit: unit)
        {
            // Even where the bucket ends exactly at the next read, an unverified join needs a break.
            let start = if let previous = tail.preceding, previous.time < tailStart {
                max(previous.time, point.time)
            } else {
                last.span.end < tailStart ? last.span.end : point.time
            }
            let span = DateInterval(start: start, end: tailStart)
            let marker = start > point.time ? start : start.addingTimeInterval(span.duration / 2)
            steps.append(.unknown(.notReported, at: marker, span: span))
        }
        var gaps: [ObservationGap] = []
        if let tailStart {
            let part = isRaw
                ? Self.rawSteps(of: tail, unit: unit, from: tailStart, now: now)
                : Self.bucketSteps(of: tail, unit: unit, from: tailStart, resolution: resolution, now: now)
            steps += part.steps
            gaps = part.gaps
        }
        HistoryStep.place(&steps)
        // Before the first bucket that holds a record there is nothing to draw: the record begins there.
        let points = steps.drop { !$0.isRecorded && $0.span.duration > 0 }.compactMap(\.point)
        // The newest point is held only when it is the sampler's newest reading: its time, and its value when it has
        // one (ruling E2).
        let current = tail.series.current(at: now)
        let read = Self.value(of: current, unit: unit)
        let holds = points.last.map { last in
            last.time == current?.time && (read == nil || Self.value(of: last, unit: unit) == read)
        } ?? false
        series = VitalSeries(readInterval: holds ? tail.series.readInterval : nil, points: points, gaps: gaps)
        // At the hour the sampler can replace the very bucket that shows the record reaches the left edge.
        let knownAtStart = isRaw && grid?.knows(resolution.bucketStart(containing: window.start)) == true
        note = Self.note(steps, in: window, stored: stored, knownAtStart: knownAtStart, tail: tail)
    }

    /// What a chart says, from its steps inside the window.
    private static func note(
        _ history: [HistoryStep],
        in window: DateInterval,
        stored: StoredHistory,
        knownAtStart: Bool,
        tail: HistoryTail
    ) -> ChartNote {
        let now = window.end
        let steps = history.filter { !$0.isBefore(window) }
        let begins = steps.first(where: \.isRecorded)?.recordStart
        let (breaks, goesOn) = HistoryStep.breaks(in: steps, window: window)
        var missing: MissingHistory?
        if !tail.reaches(window.start, at: now), let reason = Self.missingReason(stored) {
            let holdsHour = tail.reaches(now.addingTimeInterval(-3600), at: now)
            let shown: MissingHistory.Shown = holdsHour ? .lastHour : begins.map { .since($0) } ?? .nothing
            missing = MissingHistory(reason: reason, shown: shown)
        }
        // While the store has not answered, nobody knows whether the record begins before the sampler's readings.
        let isKnown = stored != .notAnswered && !knownAtStart
        let beginsInside = begins.flatMap { $0 > window.start.addingTimeInterval(tail.startTolerance) ? $0 : nil }
        return ChartNote(
            recordedSince: isKnown ? beginsInside : nil,
            missingHistory: missing,
            breaks: breaks,
            endsInBreak: goesOn
        )
    }

    /// Why history from before the sampler's readings is missing, from what the store gave.
    private static func missingReason(_ stored: StoredHistory) -> MissingHistory.Reason? {
        switch stored {
        case .unavailable: .notOpen
        case .readFailed: .notRead
        case .notRead, .notAnswered, .recorded: nil
        }
    }
}
