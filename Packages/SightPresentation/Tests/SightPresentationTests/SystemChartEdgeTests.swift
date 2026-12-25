// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// A seeded world for the hour's chart at the left edge of its window (the review of M1-13 C, ruling Z3): one source
/// on one of several rules, read since a launch less or more than an hour ago, with stretches not read, gaps, readings
/// that gave nothing or cannot be right, sometimes a stop; a store of minutes that is open, closed, failing or still
/// opening; and the tail cut to the hour, as System's feed keeps it, or not.
struct EdgeWorld: CustomStringConvertible {
    enum Store: CaseIterable {
        case open, closed, failing, opening
    }

    var points: [VitalPoint] = []
    var gaps: [ObservationGap] = []
    let rule: SamplingRule
    let unit: VitalUnit
    let workedAt: Date
    let nows: [Date]
    let store: FixtureHistory
    let state: Store
    let isCut: Bool
    var story: String

    var description: String {
        story
    }

    static let rules = [
        SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(5)),
        SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(60)),
        SamplingRule(whileWatched: .seconds(10), otherwise: .seconds(10)),
        SamplingRule(whileWatched: .seconds(1), otherwise: nil),
    ]

    /// What the sampler holds at a time from a start: the points and the gaps that began by then, cut to the hour
    /// before it when the world is.
    func tail(at time: Date, from start: Date = .distantPast) -> HistoryTail {
        let hourAgo = isCut ? time.addingTimeInterval(-3600) : .distantPast
        return HistoryTail(
            series: VitalSeries(
                readInterval: rule.whileWatched / .seconds(1),
                points: points.filter { $0.time <= time && $0.time >= max(start, hourAgo) },
                gaps: gaps.filter { $0.from <= time && $0.to >= hourAgo }
            ),
            rule: rule
        )
    }

    /// What the store answers for the hour's chart at a time, as System's feed asks it.
    func stored(at time: Date, tail: HistoryTail) async -> StoredHistory {
        guard let request = HistorySeries.request(for: .lastHour, now: time, tails: [tail]) else { return .notRead }
        switch state {
        case .closed:
            return .unavailable
        case .opening:
            return .notAnswered
        case .open, .failing:
            return await HistorySeries.read(request, of: [History.metric], from: store)[History.metric] ?? .readFailed
        }
    }

    static func make(seed: UInt64) async -> EdgeWorld {
        var random = SplitMix64(seed: seed)
        let rule = rules[Int(random.next() % UInt64(rules.count))]
        let unit: VitalUnit = random.unit() < 0.5 ? .fraction : .bytesPerSecond
        let workedAt = History.at(7200 + random.unit())
        var nows: [Date] = []
        var time = workedAt
        for _ in 0 ..< 1 + Int(random.next() % 4) {
            time = time.addingTimeInterval(0.2 + random.unit() * 19)
            nows.append(time)
        }
        let ran = random.unit() < 0.45 ? 30 + random.unit() * 3500 : 3700 + random.unit() * 2000
        let start = workedAt.addingTimeInterval(-ran)
        let stopsAt = random.unit() < 0.25 ? time.addingTimeInterval(-random.unit() * 150) : time
        // Minutes from a hash of their start, recorded up to a little before the launch.
        let through = start.addingTimeInterval(-random.unit() * 900)
        let salt = random.next()
        let store = FixtureHistory(recordedThrough: through) { _, bucket, resolution in
            guard bucket.addingTimeInterval(resolution.interval) <= through else { return History.unknown }
            var hash = SplitMix64(seed: UInt64(bitPattern: Int64(bucket.timeIntervalSince1970)) ^ salt)
            let roll = hash.unit()
            if roll < 0.1 {
                return History.unknown
            }
            if roll < 0.25 {
                return .noReadDue
            }
            return History.summary(unit == .fraction ? 0.1 + 0.8 * hash.unit() : 1000 + 9000 * hash.unit())
        }
        let state = Store.allCases[Int(random.next() % 4)]
        if state == .failing {
            await store.fail(with: .readFailed)
        }
        var world = EdgeWorld(
            rule: rule,
            unit: unit,
            workedAt: workedAt,
            nows: nows,
            store: store,
            state: state,
            isCut: random.unit() < 0.7,
            story: "seed \(seed), rule \(rule), \(state), ran \(Int(ran)), stops \(Int(History.seconds(stopsAt)))"
        )
        world.read(from: start, through: time, stopsAt: stopsAt, random: &random)
        return world
    }

    /// The sampler's readings at the rule's watched interval, with quiet stretches, gaps and odd readings.
    private mutating func read(from start: Date, through last: Date, stopsAt: Date, random: inout SplitMix64) {
        let cadence = rule.whileWatched / .seconds(1)
        let low = unit == .fraction ? 0.05 : 1000.0
        var second = start.timeIntervalSince1970.rounded(.down) + (random.unit() < 0.5 ? 0 : 0.37)
        while second <= last.timeIntervalSince1970 {
            let time = Date(timeIntervalSince1970: second)
            let roll = random.unit()
            if roll < 0.006 {
                let quiet = (2 + random.unit() * 200).rounded()
                story += ", quiet \(Int(History.seconds(time)))+\(Int(quiet))"
                second += quiet
                continue
            }
            if roll < 0.012 {
                let length = cadence * Double(1 + Int(random.next() % 20))
                if let gap = ObservationGap(from: time, to: time.addingTimeInterval(length), reason: .sourceFailed) {
                    gaps.append(gap)
                }
                second += length
                continue
            }
            if time <= stopsAt {
                let reading: Observed<Double> = switch random.unit() {
                case ..<0.01: .unknown(.notReported)
                case ..<0.013: .known(unit == .fraction ? 1.5 : -3)
                default: .known(low * (1 + 9 * random.unit()))
                }
                points.append(VitalPoint(time: time, reading: reading))
            }
            second += cadence
        }
    }
}

/// The hour's line between two workings-out against working it out again, at the window's left edge too (ruling Z3):
/// a working-out takes the tail from where it begins and the store from the minute before the window's, so nothing the
/// last working-out held before those may reach the line.
@Suite(.hangCeiling)
struct SystemChartEdgeTests {
    /// The lines a series draws over the hour ending at a time.
    static func lines(_ series: VitalSeries, unit: VitalUnit, endingAt now: Date) -> [[String]] {
        let metric = VitalMetric(unit: unit, availability: .available, series: series)
        return metric.lines(in: ChartRange.lastHour.window(endingAt: now)).map { run in
            run.map { String(format: "%.4f=%.6g", History.seconds($0.time), $0.value) }
        }
    }

    /// Over 400 seeded worlds: wherever the chart can be drawn as worked out with the readings since added, it draws
    /// the lines working it out again would, left edge and hold included; where it cannot (its tail first reaches the
    /// window's start, or stops reaching it, or begins elsewhere while it does not), System's feed works it out again.
    @Test func `the hour's line between workings-out is a working-out's, at the left edge too`() async {
        var stitched = 0
        var reworked = 0
        for seed in 0 ..< 400 {
            let world = await EdgeWorld.make(seed: UInt64(seed) &* 0x2545_F491_4F6C_DD1D &+ 99)
            let first = world.tail(at: world.workedAt)
            let chart = await SystemChart(
                range: .lastHour,
                now: world.workedAt,
                unit: world.unit,
                stored: world.stored(at: world.workedAt, tail: first),
                tail: first
            )
            for now in world.nows {
                let tail = world.tail(at: now)
                let start = SystemChart.TailStart(of: tail, at: now)
                guard chart.stitches(start, startTolerance: tail.startTolerance, at: now) else {
                    reworked += 1
                    continue
                }
                stitched += 1
                let since = world.tail(at: now, from: chart.anchor ?? .distantPast)
                let drawn = chart.series(tail: since, unit: world.unit, now: now, start: start)
                let fresh = await HistorySeries(
                    range: .lastHour,
                    now: now,
                    unit: world.unit,
                    stored: world.stored(at: now, tail: tail),
                    tail: tail
                ).series
                let story = "\(world), now +\(now.timeIntervalSince(world.workedAt))"
                #expect(
                    Self.lines(drawn, unit: world.unit, endingAt: now)
                        == Self.lines(fresh, unit: world.unit, endingAt: now),
                    "\(story)"
                )
                #expect(drawn.readInterval == fresh.readInterval, "\(story)")
            }
        }
        #expect(stitched > 10 * reworked, "stitched \(stitched), worked out again \(reworked)")
        print("Edge worlds: stitched \(stitched), worked out again \(reworked)")
    }

    /// After a launch the tail does not reach the window's start, and the store fills in before it. A gap the sampler
    /// records later, beginning before the tail's first reading, moves where the tail begins, and so where the store
    /// stops: the line drawn on from the last working-out would run through the store's minutes where a working-out
    /// now breaks, so the chart cannot be drawn on and is worked out again.
    @Test func `a tail that begins elsewhere while it does not reach the window's start is worked out again`() async {
        let store = FixtureHistory.known(0.4, through: History.at(-1800))
        let gap = History.gap(-2400, -1800, .notRunning)
        let readings = History.readings(from: -1800, to: 130, 0.3)
        let before = History.tail(readings.filter { $0.time <= History.at(100) })
        let after = History.tail(readings, gaps: [gap])
        let read = { (time: Date, tail: HistoryTail) async -> StoredHistory in
            guard let request = HistorySeries.request(for: .lastHour, now: time, tails: [tail]) else {
                return .notRead
            }
            return await HistorySeries.read(request, of: [History.metric], from: store)[History.metric] ?? .readFailed
        }
        let workedAt = History.at(100)
        let now = History.at(130)
        let chart = await SystemChart(
            range: .lastHour,
            now: workedAt,
            unit: .fraction,
            stored: read(workedAt, before),
            tail: before
        )
        let start = SystemChart.TailStart(of: after, at: now)
        #expect(start.record == History.at(-2400))
        #expect(!chart.stitches(start, startTolerance: after.startTolerance, at: now))
        // Drawn on anyway, the line would not be a working-out's.
        let since = History.tail(History.readings(from: 100, to: 130, 0.3), gaps: [gap])
        let drawn = chart.series(tail: since, unit: .fraction, now: now, start: start)
        let stored = await read(now, after)
        let fresh = HistorySeries(range: .lastHour, now: now, unit: .fraction, stored: stored, tail: after)
        let lines = Self.lines(fresh.series, unit: .fraction, endingAt: now)
        #expect(Self.lines(drawn, unit: .fraction, endingAt: now) != lines)
    }

    /// The store's minute before the window's had no read due: a working-out now begins with it, so it draws no line
    /// to the left edge from the known minute before that, which the last working-out held.
    @Test func `a minute with no read due before the window: no line from the minute before it`() async {
        // At 10:02:10 the window starts at 9:02:10; its minute before is 9:01, which had no read due.
        let now = History.at(130)
        let workedAt = History.at(100)
        let store = FixtureHistory(recordedThrough: History.at(-1800)) { _, start, _ in
            switch History.seconds(start) {
            case -3540: .noReadDue
            case ..<(-1800): History.summary(0.4)
            default: History.unknown
            }
        }
        let tail = { (time: Date) in History.tail(History.readings(from: -1500, to: History.seconds(time), 0.3)) }
        let read = { (time: Date) async -> StoredHistory in
            guard let request = HistorySeries.request(for: .lastHour, now: time, tails: [tail(time)]) else {
                return .notRead
            }
            return await HistorySeries.read(request, of: [History.metric], from: store)[History.metric] ?? .readFailed
        }
        let chart = await SystemChart(
            range: .lastHour,
            now: workedAt,
            unit: .fraction,
            stored: read(workedAt),
            tail: tail(workedAt)
        )
        let since = History.tail(History.readings(from: 100, to: 130, 0.3))
        let start = SystemChart.TailStart(of: tail(now), at: now)
        #expect(chart.stitches(start, startTolerance: tail(now).startTolerance, at: now))
        let stitched = chart.series(tail: since, unit: .fraction, now: now, start: start)
        let fresh = await HistorySeries(range: .lastHour, now: now, unit: .fraction, stored: read(now), tail: tail(now))
        let lines = Self.lines(fresh.series, unit: .fraction, endingAt: now)
        #expect(Self.lines(stitched, unit: .fraction, endingAt: now) == lines)
        #expect(lines.first?.first?.hasPrefix("-3450.0000=") == true)
    }
}
