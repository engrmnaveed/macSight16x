// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals

/// One line of a seeded random chart over one range: the store's answer and the sampler's tail, made to hold what the
/// review found the blocking cases with: launches while the store writes nothing, a first run with an empty store, a
/// store that did not open or could not be read, a source not read for a while with no gap, slow sources, readings
/// that gave nothing or cannot be right, the clock set back, and buckets the store left out or gave twice. With the
/// second check's additions: "now" anywhere in a quarter of an hour, and charts of two lines whose store is read for
/// both, so a line the sampler covers is given buckets it must not use. Its rules are in `RandomHistory+Rules`.
struct RandomHistory {
    typealias Fix = History

    let range: ChartRange
    let now: Date
    let window: DateInterval
    let stored: StoredHistory
    let tail: HistoryTail
    /// What kind of world it is, for a failure's message.
    let kind: String
    /// The times of the tail's valid readings at or before now, and of its readings that gave nothing or cannot be
    /// right, in order.
    let knownTimes: [Date]
    let unknownTimes: [Date]
    /// The lowest and highest value any valid reading or bucket has, so an average of them stays inside.
    static let values = 0.1 ... 1.0

    init(range: ChartRange, now: Date, stored: StoredHistory, tail: HistoryTail, kind: String) {
        self.range = range
        self.now = now
        self.stored = stored
        self.tail = tail
        self.kind = kind
        window = range.window(endingAt: now)
        knownTimes = tail.series.points.filter { $0.time <= now && Self.isValid($0) }.map(\.time)
        unknownTimes = tail.series.points.filter { !Self.isValid($0) }.map(\.time)
    }

    /// The lines of one random chart: one, or two whose store is read for both. "Now" is anywhere from 10:01:40 to
    /// 10:16:40, across a whole quarter of an hour.
    static func chart(range: ChartRange, random: inout SplitMix64) -> [RandomHistory] {
        let now = Fix.at(100 + random.unit() * 900)
        let count = random.unit() < 0.3 ? 2 : 1
        let tails = (0 ..< count).map { _ in makeTail(now: now, random: &random) }
        let stores = makeStores(range: range, now: now, tails: tails.map(\.0), random: &random)
        return zip(tails, stores).enumerated().map { index, line in
            let which = count == 1 ? "" : "line \(index + 1) of \(count): "
            return RandomHistory(
                range: range,
                now: now,
                stored: line.1.0,
                tail: line.0.0,
                kind: which + line.0.1 + ", " + line.1.1
            )
        }
    }

    /// Whether a reading is a value that can be right in a share.
    static func isValid(_ point: VitalPoint) -> Bool {
        if case let .known(value) = point.reading {
            return VitalUnit.fraction.value(of: value) != nil
        }
        return false
    }

    /// The series made of the world.
    func history() -> HistorySeries {
        HistorySeries(range: range, now: now, unit: .fraction, stored: stored, tail: tail)
    }

    // MARK: The tail

    private static func makeTail(now: Date, random: inout SplitMix64) -> (HistoryTail, String) {
        let interval = [1.0, 1, 5, 60, 300][Int(random.unit() * 5)]
        let slowest = interval >= 60 ? interval : 5
        let age = random.unit()
        let start = age < 0.4 ? now.addingTimeInterval(-60 - random.unit() * 2400)
            : age < 0.5 ? now.addingTimeInterval(-random.unit() * 180)
            : now.addingTimeInterval(-3600 + random.unit() * interval)
        var slots = Array(stride(from: start, through: now, by: interval))
        var gaps: [ObservationGap] = []
        for _ in 0 ..< Int(random.unit() * 4) where slots.count > 2 {
            let from = slots[Int(random.unit() * Double(slots.count - 1))]
            let to = from.addingTimeInterval(Double(1 + Int(random.unit() * 200 / interval)) * interval)
            if let gap = ObservationGap(from: from, to: to, reason: .sourceFailed) {
                gaps.append(gap)
            }
            slots.removeAll { $0 >= from && $0 < to }
        }
        var kind = age < 0.4 ? "young tail" : age < 0.5 ? "very young tail" : "full tail"
        if random.unit() < 0.15, slots.count > 10 {
            // Not read for a while, with no gap: the source was unavailable, or not watched.
            let first = Int(random.unit() * Double(slots.count - 5))
            slots.removeSubrange(first ..< min(slots.count, first + 2 + Int(random.unit() * 400 / interval)))
            kind += ", silent stretch"
        }
        var points = slots.map { VitalPoint(time: $0, reading: Self.reading(&random)) }
        if random.unit() < 0.1 {
            // The clock was set back: a reading dated after now.
            points.append(VitalPoint(time: now.addingTimeInterval(1 + random.unit() * 30), reading: .known(0.5)))
        }
        let series = VitalSeries(readInterval: interval, points: points, gaps: gaps)
        return (HistoryTail(series: series, slowestInterval: slowest), kind + ", read every \(Int(interval)) s")
    }

    /// A reading: mostly a value that can be right, sometimes one that gave nothing or cannot be right.
    private static func reading(_ random: inout SplitMix64) -> Observed<Double> {
        let draw = random.unit()
        return draw < 0.03 ? .unknown(.notReported)
            : draw < 0.035 ? .known(.nan)
            : draw < 0.04 ? .known(-0.2)
            : draw < 0.045 ? .known(1.5)
            : .known(values.lowerBound + random.unit() * 0.9)
    }

    // MARK: The store

    /// What one read of the store gives each line of a chart: the same refusal for all of them, or each metric's
    /// buckets over the range that all the chart's tails need.
    private static func makeStores(
        range: ChartRange,
        now: Date,
        tails: [HistoryTail],
        random: inout SplitMix64
    ) -> [(StoredHistory, String)] {
        let draw = random.unit()
        guard let request = HistorySeries.request(for: range, now: now, tails: tails) else {
            return tails.map { _ in (.notRead, "store not read") }
        }
        guard draw < 0.88 else {
            return tails.map { _ in draw < 0.96 ? (.unavailable, "no store") : (.readFailed, "failed read") }
        }
        let coverage = tails.compactMap { $0.coverageStart(at: now) }.min() ?? now
        let launched = coverage > now.addingTimeInterval(-3000)
        let quiet = launched && (random.unit() < 0.5 || coverage > now.addingTimeInterval(-900))
        // In its quiet fifteen minutes after a launch the store ends where the previous run did; otherwise it is a
        // minute or two behind now.
        let recorded = quiet
            ? HistoryResolution.minute.bucketStart(containing: coverage.addingTimeInterval(-random.unit() * 3000))
            : HistoryResolution.minute.bucketStart(containing: now.addingTimeInterval(-60 - random.unit() * 70))
        return tails.map { _ in
            // A first run's store, or one new to the metric, has nothing for it.
            let firstRun = random.unit() < 0.1
            let through: Date? = firstRun ? nil : recorded
            let installed = random.unit() < 0.3
                ? request.range.start.addingTimeInterval(random.unit() * request.range.duration) : .distantPast
            var buckets = request.resolution.bucketStarts(covering: request.range).map { start in
                HistoryBucket(start: start, content: content(
                    start: start,
                    length: request.resolution.interval,
                    through: start >= installed ? through : nil,
                    random: &random
                ))
            }
            let kind = (firstRun ? "first run" : quiet ? "store in its quiet minutes" : "store") + damage(
                &buckets,
                &random
            )
            return (
                .recorded(RecordedHistory(
                    metric: Fix.metric,
                    resolution: request.resolution,
                    buckets: buckets,
                    gaps: [],
                    recordedThrough: through
                )),
                kind
            )
        }
    }

    /// A stored bucket: unknown where the store has not written; otherwise mostly known, sometimes unknown, with no
    /// read due, or holding a value that cannot be right.
    private static func content(
        start: Date,
        length: TimeInterval,
        through: Date?,
        random: inout SplitMix64
    ) -> HistoryBucket.Content {
        guard let through, start < through else { return .unknown(.notReported) }
        let pick = random.unit()
        if start.addingTimeInterval(length) > through, pick < 0.5 {
            return .unknown(.notReported)
        }
        if pick < 0.02 {
            return .summary(BucketSummary(average: 0.9, minimum: 0.5, maximum: 1.5, last: 1, coverage: 1))
        }
        return pick < 0.7 ? Fix.summary(values.lowerBound + random.unit() * 0.9)
            : pick < 0.88 ? .unknown(.notReported) : .noReadDue
    }

    /// Sometimes leaves buckets out, or gives one twice with another content, as a faulty provider might.
    private static func damage(_ buckets: inout [HistoryBucket], _ random: inout SplitMix64) -> String {
        guard !buckets.isEmpty else { return "" }
        let draw = random.unit()
        if draw < 0.05 {
            let first = Int(random.unit() * Double(buckets.count))
            buckets.removeSubrange(first ..< min(buckets.count, first + 1 + Int(random.unit() * 50)))
            return ", buckets left out"
        }
        if draw < 0.1 {
            let index = Int(random.unit() * Double(buckets.count))
            buckets.append(HistoryBucket(start: buckets[index].start, content: Fix.summary(0.55)))
            return ", a bucket given twice"
        }
        return ""
    }
}
