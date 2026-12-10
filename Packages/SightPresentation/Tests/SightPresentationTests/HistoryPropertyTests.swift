// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The three rules a chart's history keeps, over seeded random stores and tails at every range: a point is never dated
/// after now; an unknown is never shown as a value; a line is never joined across a stretch in which nothing was known.
struct HistoryPropertyTests {
    typealias Fix = History

    @Test(arguments: ChartRange.allCases)
    func `the three rules hold for random histories`(range: ChartRange) {
        for seed in 0 ..< 150 as Range<UInt64> {
            var random = SplitMix64(seed: seed &* 7919 &+ UInt64(range.duration))
            let world = RandomHistory(range: range, random: &random)
            let history = HistorySeries(
                range: range,
                now: world.now,
                unit: .fraction,
                stored: world.stored,
                tail: world.tail
            )
            let problems = world.problems(with: history)
            #expect(problems.isEmpty, "seed \(seed): \(problems.prefix(3).joined(separator: "; "))")
        }
    }
}

/// A seeded random store and tail for one range, and the rules checked against what is made of them.
struct RandomHistory {
    typealias Fix = History

    let range: ChartRange
    let now: Date
    let window: DateInterval
    let stored: StoredHistory
    let tail: HistoryTail
    /// The times of the tail's known readings at or before now, and of its readings that gave nothing, in order.
    let knownTimes: [Date]
    let unknownTimes: [Date]
    /// The lowest and highest value any known reading or bucket has, so an average of them stays inside.
    static let values = 0.1 ... 1.0

    init(range: ChartRange, random: inout SplitMix64) {
        let now = Fix.at(100 + random.unit() * 60)
        let tail = Self.makeTail(now: now, random: &random)
        self.range = range
        self.now = now
        self.tail = tail
        window = range.window(endingAt: now)
        stored = Self.makeStore(range: range, now: now, tail: tail, random: &random)
        knownTimes = tail.series.points.filter { $0.time <= now && Self.isKnown($0) }.map(\.time)
        unknownTimes = tail.series.points.filter { !Self.isKnown($0) }.map(\.time)
    }

    // MARK: Making them

    private static func makeTail(now: Date, random: inout SplitMix64) -> HistoryTail {
        let interval = [1.0, 1, 5, 60][Int(random.unit() * 4)]
        let slowest = interval == 60 ? 60.0 : 5
        let young = random.unit() < 0.4
        let coverage = young ? now.addingTimeInterval(-60 - random.unit() * 2400)
            : now.addingTimeInterval(-3600 + random.unit() * interval)
        var slots = Array(stride(from: coverage, through: now, by: interval))
        var gaps: [ObservationGap] = []
        for _ in 0 ..< Int(random.unit() * 4) where slots.count > 2 {
            let first = Int(random.unit() * Double(slots.count - 1))
            let length = 1 + Int(random.unit() * 200 / interval)
            let from = slots[first]
            let to = from.addingTimeInterval(Double(length) * interval)
            if let gap = ObservationGap(from: from, to: to, reason: .sourceFailed) {
                gaps.append(gap)
            }
            slots.removeAll { $0 >= from && $0 < to }
        }
        var points = slots.map { time in
            let draw = random.unit()
            let reading: Observed<Double> = draw < 0.03 ? .unknown(.notReported)
                : draw < 0.035 ? .known(.nan) : .known(Self.values.lowerBound + random.unit() * 0.9)
            return VitalPoint(time: time, reading: reading)
        }
        if random.unit() < 0.1 {
            // The clock was set back: a reading dated after now.
            points.append(VitalPoint(time: now.addingTimeInterval(1 + random.unit() * 30), reading: .known(0.5)))
        }
        return HistoryTail(
            series: VitalSeries(readInterval: interval, points: points, gaps: gaps),
            slowestInterval: slowest
        )
    }

    private static func makeStore(
        range: ChartRange,
        now: Date,
        tail: HistoryTail,
        random: inout SplitMix64
    ) -> StoredHistory {
        let draw = random.unit()
        guard let request = HistorySeries.request(for: range, now: now, tails: [tail]) else { return .notRead }
        guard draw < 0.85 else { return draw < 0.95 ? .unavailable : .readFailed }
        let resolution = request.resolution
        let coverage = tail.coverageStart(at: now) ?? now
        // A launch: the store ends where the previous run did. Otherwise it is a minute or two behind now.
        let through = coverage > now.addingTimeInterval(-3000)
            ? HistoryResolution.minute.bucketStart(containing: coverage.addingTimeInterval(-random.unit() * 3000))
            : HistoryResolution.minute.bucketStart(containing: now.addingTimeInterval(-60 - random.unit() * 70))
        let installed = random.unit() < 0.3 ? request.range.start
            .addingTimeInterval(random.unit() * request.range.duration)
            : .distantPast
        let buckets = resolution.bucketStarts(covering: request.range).map { start in
            let end = start.addingTimeInterval(resolution.interval)
            guard start >= installed, start < through else {
                return HistoryBucket(start: start, content: .unknown(.notReported))
            }
            let pick = random.unit()
            let content: HistoryBucket.Content = end > through && pick < 0.5 ? .unknown(.notReported)
                : pick < 0.7 ? Fix.summary(Self.values.lowerBound + random.unit() * 0.9)
                : pick < 0.88 ? .unknown(.notReported) : .noReadDue
            return HistoryBucket(start: start, content: content)
        }
        return .recorded(RecordedHistory(
            metric: Fix.metric,
            resolution: resolution,
            buckets: buckets,
            gaps: [],
            recordedThrough: through
        ))
    }

    // MARK: The rules

    /// What breaks a rule, in words; empty when every rule holds.
    func problems(with history: HistorySeries) -> [String] {
        var problems: [String] = []
        for point in history.series.points where point.time > now {
            problems.append("a point at \(Fix.seconds(point.time)) is after now \(Fix.seconds(now))")
        }
        for gap in history.series.gaps where gap.from > now {
            problems.append("a gap starts after now")
        }
        for point in history.series.points {
            // A reading that is not a number is one the views show as a value that cannot be right; nothing made it up.
            if case let .known(value) = point.reading, value.isFinite, !Self.values.contains(value) {
                problems.append("a known point of \(value) at \(Fix.seconds(point.time)) came from nothing known")
            }
        }
        problems += joins(in: history)
        problems += noteProblems(history.note)
        return problems
    }

    /// Every place a drawn line joins across a stretch in which nothing was known.
    private func joins(in history: HistorySeries) -> [String] {
        let metric = VitalMetric(unit: .fraction, availability: .available, series: history.series)
        let lines = metric.lines(in: window)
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

    /// Stretches that a line must not join across: the store's unknown buckets where the sampler cannot help, and the
    /// sampler's buckets in which nothing known was read and a gap or a reading that gave nothing says why.
    private func forbiddenSpans() -> [DateInterval] {
        let coverage = tail.coverageStart(at: now)
        var spans: [DateInterval] = []
        if case let .recorded(recorded) = stored {
            let length = recorded.resolution.interval
            for bucket in recorded.buckets where bucket.summary == nil && bucket.content != .noReadDue {
                let span = DateInterval(start: bucket.start, duration: length)
                if coverage.map({ span.end <= $0 }) ?? true {
                    spans.append(span)
                }
            }
            if range == .lastHour, let coverage {
                // Between the store's last whole minute and the sampler's first reading, after a launch.
                let minute = HistoryResolution.minute.bucketStart(containing: coverage)
                if minute < coverage {
                    spans.append(DateInterval(start: minute, end: coverage))
                }
            }
        }
        guard range != .lastHour, let coverage else { return spans }
        let resolution = storedResolution
        var start = resolution.bucketStart(atOrAfter: coverage)
        while start.addingTimeInterval(resolution.interval) <= now {
            let span = DateInterval(start: start, duration: resolution.interval)
            if !tailHasKnownReading(in: span), tailAttestsMissing(in: span) {
                spans.append(span)
            }
            start = start.addingTimeInterval(resolution.interval)
        }
        return spans
    }

    /// Moments a line of the sampler's own readings must not join across: where a gap starts, and readings that gave
    /// nothing.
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

    private static func isKnown(_ point: VitalPoint) -> Bool {
        if case let .known(value) = point.reading {
            return value.isFinite
        }
        return false
    }

    private func tailHasKnownReading(in span: DateInterval) -> Bool {
        let first = Self.firstIndex(in: knownTimes, atOrAfter: span.start)
        return first < knownTimes.endIndex && knownTimes[first] < span.end
    }

    private func tailAttestsMissing(in span: DateInterval) -> Bool {
        let first = Self.firstIndex(in: unknownTimes, atOrAfter: span.start)
        return tail.series.gaps.contains { $0.from < span.end && $0.to > span.start }
            || first < unknownTimes.endIndex && unknownTimes[first] < span.end
    }

    /// The index of the first time at or after a time in times in order, or the end.
    private static func firstIndex(in times: [Date], atOrAfter time: Date) -> Int {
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
    private static func firstIndex(in times: [Date], after time: Date) -> Int {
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

    /// Whether the sampler's newest reading at or before now is known and no gap started after it.
    private func tailEndsKnown() -> Bool {
        guard let newest = tail.series.current(at: now), Self.isKnown(newest) else { return false }
        return !tail.series.gaps.contains { $0.from > newest.time && $0.from <= now }
    }

    /// A note's breaks lie inside the window, in order, apart, and each lasts a while.
    private func noteProblems(_ note: ChartNote) -> [String] {
        var problems: [String] = []
        for gap in note.breaks where gap.start < window.start || gap.end > now || gap.duration <= 0 {
            problems.append("a break \(Fix.seconds(gap.start))–\(Fix.seconds(gap.end)) is outside the window or empty")
        }
        for (earlier, later) in zip(note.breaks, note.breaks.dropFirst()) where earlier.end > later.start {
            problems.append("breaks overlap or are out of order")
        }
        return problems
    }
}

/// A small seeded generator, so a random test fails the same way every time.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number from 0 up to, not including, 1.
    mutating func unit() -> Double {
        Double(next() >> 11) / Double(1 << 53)
    }
}
