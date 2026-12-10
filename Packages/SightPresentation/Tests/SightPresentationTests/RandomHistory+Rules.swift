// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals

/// The rules a random world's series must keep.
extension RandomHistory {
    /// What breaks a rule, in words; empty when every rule holds.
    func problems() -> [String] {
        let history = history()
        var problems: [String] = []
        for point in history.series.points where point.time > now {
            problems.append("a point at \(Fix.seconds(point.time)) is after now \(Fix.seconds(now))")
        }
        for gap in history.series.gaps where gap.from > now {
            problems.append("a gap starts after now")
        }
        for point in history.series.points {
            if case let .known(value) = point.reading, !Self.values.contains(value) {
                problems.append("a known point of \(value) at \(Fix.seconds(point.time)) is not a valid reading's")
            }
        }
        problems += joins(in: history)
        problems += noteProblems(history.note)
        problems += readingProblems(history)
        problems += orderProblems(history)
        return problems
    }

    // MARK: Joins

    /// Every place a drawn line joins across a stretch in which nothing was known.
    private func joins(in history: HistorySeries) -> [String] {
        let lines = VitalMetric(unit: .fraction, availability: .available, series: history.series).lines(in: window)
        let spans = forbiddenSpans().sorted { $0.start < $1.start }
        // The earliest end among the spans from each one on, so one search finds whether any lies between two points.
        var earliestEnd = spans.map(\.end)
        for index in earliestEnd.indices.reversed().dropFirst() {
            earliestEnd[index] = min(earliestEnd[index], earliestEnd[index + 1])
        }
        let starts = spans.map(\.start)
        let instants = forbiddenInstants().sorted()
        var problems: [String] = []
        for line in lines {
            for (earlier, later) in zip(line, line.dropFirst()) {
                let span = Self.firstIndex(in: starts, atOrAfter: earlier.time)
                if span < spans.endIndex, earliestEnd[span] <= later.time {
                    problems.append("joined across \(Fix.seconds(earlier.time))–\(Fix.seconds(later.time))")
                }
                let instant = Self.firstIndex(in: instants, after: earlier.time)
                if instant < instants.endIndex, instants[instant] < later.time {
                    problems.append("joined across a break at \(Fix.seconds(instants[instant]))")
                }
            }
        }
        if let held = lines.last?.last, held.time == now, !tailEndsKnown() {
            problems.append("held to now across a reading that gave nothing or an open gap")
        }
        return problems
    }

    /// Stretches that a line must not join across: the store's unknown buckets where the sampler cannot help; at 1 h,
    /// the time between the store and a sampler started late, and two readings further apart than the quiet rule
    /// allows; at longer ranges, the sampler's buckets in which nothing known was read and a gap, a reading that gave
    /// nothing, or reads too far apart say why.
    private func forbiddenSpans() -> [DateInterval] {
        let coverage = tail.coverageStart(at: now)
        var spans = storeSpans(before: coverage)
        let times = tail.series.points.filter { $0.time <= now }.map(\.time)
        guard range != .lastHour else {
            return spans + zip(times, times.dropFirst()).compactMap { earlier, later in
                later.timeIntervalSince(earlier) >= 2 * tail.slowestInterval
                    ? DateInterval(start: earlier, end: later) : nil
            }
        }
        guard let coverage else { return spans }
        let resolution = storedResolution
        var start = resolution.bucketStart(atOrAfter: coverage)
        while start.addingTimeInterval(resolution.interval) <= now {
            let span = DateInterval(start: start, duration: resolution.interval)
            if !hasValidReading(in: span), attestsMissing(in: span, times: times) {
                spans.append(span)
            }
            start = start.addingTimeInterval(resolution.interval)
        }
        return spans
    }

    /// The store's buckets in which nothing is known, where the sampler cannot help: unknown ones, and those of the
    /// range's grid it gave nothing for (ruling C8); at 1 h, the time between the store and a sampler started late.
    private func storeSpans(before coverage: Date?) -> [DateInterval] {
        guard case let .recorded(recorded) = stored else { return [] }
        let length = recorded.resolution.interval
        let given = Set(recorded.buckets.map(\.start))
        let earliest = recorded.resolution.bucketStart(containing: window.start.addingTimeInterval(-length))
        let missing = recorded.resolution.bucketStarts(covering: DateInterval(start: earliest, end: now))
            .filter { !given.contains($0) }
        let unknown = recorded.buckets.filter { $0.summary == nil && $0.content != .noReadDue }.map(\.start)
        var spans = (unknown + missing).map { DateInterval(start: $0, duration: length) }
            .filter { span in coverage.map { span.end <= $0 } ?? true }
        if range == .lastHour, let coverage, !tail.reaches(window.start, at: now) {
            let minute = HistoryResolution.minute.bucketStart(containing: coverage)
            if minute < coverage {
                spans.append(DateInterval(start: minute, end: coverage))
            }
        }
        return spans
    }

    /// Moments a line of the sampler's own readings must not join across: where a gap starts, and readings that gave
    /// nothing or cannot be right.
    private func forbiddenInstants() -> [Date] {
        guard range == .lastHour else { return [] }
        return unknownTimes.filter { $0 <= now } + tail.series.gaps.map(\.from).filter { $0 <= now }
    }

    private var storedResolution: HistoryResolution {
        if case let .recorded(recorded) = stored {
            return recorded.resolution
        }
        return HistorySeries.resolution(for: range)
    }

    private func hasValidReading(in span: DateInterval) -> Bool {
        let first = Self.firstIndex(in: knownTimes, atOrAfter: span.start)
        return first < knownTimes.endIndex && knownTimes[first] < span.end
    }

    /// Whether the sampler says nothing was known in a stretch: a gap overlaps it, a reading in it gave nothing or
    /// cannot be right, or no reading is in it and the reads around it are too far apart to have followed one another.
    private func attestsMissing(in span: DateInterval, times: [Date]) -> Bool {
        let first = Self.firstIndex(in: unknownTimes, atOrAfter: span.start)
        if tail.series.gaps.contains(where: { $0.from < span.end && $0.to > span.start })
            || first < unknownTimes.endIndex && unknownTimes[first] < span.end
        {
            return true
        }
        let next = Self.firstIndex(in: times, atOrAfter: span.start)
        guard next > 0, next < times.endIndex, times[next] >= span.end else { return false }
        return times[next].timeIntervalSince(times[next - 1]) >= 2 * tail.slowestInterval
    }

    /// Whether the sampler's newest reading at or before now is valid and no gap started after it.
    private func tailEndsKnown() -> Bool {
        guard let newest = tail.series.current(at: now), Self.isValid(newest) else { return false }
        return !tail.series.gaps.contains { $0.from > newest.time && $0.from <= now }
    }

    // MARK: The note, and the readings

    /// A note's breaks lie inside the window, in order, apart, and each lasts a while; "Recorded since" is never later
    /// than the first reading; and "the last hour" is said only when the sampler holds it.
    private func noteProblems(_ note: ChartNote) -> [String] {
        var problems: [String] = []
        for gap in note.breaks where gap.start < window.start || gap.end > now || gap.duration <= 0 {
            problems.append("a break \(Fix.seconds(gap.start))–\(Fix.seconds(gap.end)) is outside the window or empty")
        }
        for (earlier, later) in zip(note.breaks, note.breaks.dropFirst()) where earlier.end > later.start {
            problems.append("breaks overlap or are out of order")
        }
        if let since = note.recordedSince, let first = knownTimes.first(where: { $0 >= window.start }), since > first {
            problems.append("recorded since \(Fix.seconds(since)), after a reading at \(Fix.seconds(first))")
        }
        if note.missingHistory?.shown == .lastHour, !tail.reaches(now.addingTimeInterval(-3600), at: now) {
            problems.append("the caption says the last hour, but the sampler holds less")
        }
        return problems
    }

    /// The review's two checks: no break covers a valid reading, and no valid reading in the window is lost: at 1 h it
    /// is drawn as itself, at longer ranges by a known point in its bucket.
    private func readingProblems(_ history: HistorySeries) -> [String] {
        let known = history.series.points.filter {
            if case .known = $0.reading {
                true
            } else {
                false
            }
        }.map(\.time)
        let resolution = storedResolution
        var problems: [String] = []
        for time in knownTimes where time >= window.start {
            if let gap = history.note.breaks.first(where: { $0.start < time && time < $0.end }) {
                problems.append("a break \(Fix.seconds(gap.start))–\(Fix.seconds(gap.end)) covers a reading")
                break
            }
            let start = range == .lastHour ? time : resolution.bucketStart(containing: time)
            let end = range == .lastHour ? time : start.addingTimeInterval(resolution.interval)
            let index = Self.firstIndex(in: known, atOrAfter: start)
            guard index < known.endIndex, known[index] <= end else {
                problems.append("the reading at \(Fix.seconds(time)) is lost, with nothing said")
                break
            }
        }
        return problems
    }

    /// The same inputs given in another order make the same series and note.
    private func orderProblems(_ history: HistorySeries) -> [String] {
        guard case let .recorded(recorded) = stored else { return [] }
        let reversed = StoredHistory.recorded(RecordedHistory(
            metric: recorded.metric,
            resolution: recorded.resolution,
            buckets: recorded.buckets.reversed(),
            gaps: recorded.gaps,
            recordedThrough: recorded.recordedThrough
        ))
        let series = tail.series
        let tail = HistoryTail(
            series: VitalSeries(readInterval: series.readInterval, points: series.points.reversed(), gaps: series.gaps),
            slowestInterval: tail.slowestInterval
        )
        let again = HistorySeries(range: range, now: now, unit: .fraction, stored: reversed, tail: tail)
        return again == history ? [] : ["the order of the store's buckets changes the result"]
    }

    // MARK: Searching

    /// The index of the first time at or after a time in times in order, or the end.
    static func firstIndex(in times: [Date], atOrAfter time: Date) -> Int {
        var low = 0
        var high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] < time {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }

    /// The index of the first time strictly after a time in times in order, or the end.
    static func firstIndex(in times: [Date], after time: Date) -> Int {
        var low = 0
        var high = times.count
        while low < high {
            let middle = (low + high) / 2
            if times[middle] <= time {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
