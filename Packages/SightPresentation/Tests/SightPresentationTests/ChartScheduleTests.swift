// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// Count runs after thinning, as well as the breaks VoiceOver gets. The CPU metric carries each rule in turn.
@Suite(.hangCeiling)
struct ChartScheduleTests {
    static let rules = SystemTable.laptop.values.map(\.rule) + [1, 5, 30, 60, 300].map {
        SamplingRule(whileWatched: .seconds($0), otherwise: nil)
    }

    struct Schedule {
        let index: Int
        let delay: Double
        let sleeps: Bool

        var rule: SamplingRule {
            index < rules.count ? rules[index] : SamplingRule(whileWatched: .seconds(1), otherwise: .seconds(30))
        }

        var table: [MetricSourceID: SourceCapabilities] {
            [CPUFacts.source: SourceCapabilities(coverage: SystemTable.cpu.coverage, rule: rule)]
        }

        func pace(_ second: Int) -> Int {
            if index < rules.count {
                return Int(rule.whileWatched.components.seconds)
            }
            switch second {
            case 300 ..< 600: return 5
            case 600 ..< 1200: return 30
            default: return 1
            }
        }

        func sample(_ second: Int) -> MetricSample {
            MetricSample(
                source: CPUFacts.source, time: History.at(Double(second) + delay),
                readings: [History.metric: .known(0.3), MetricID(CPUMetric.user): .known(0.2)]
            )
        }

        func samples(from start: Int, to end: Int, skipping sleep: Range<Int>) -> [MetricSample] {
            var samples: [MetricSample] = []
            var second = start
            while second <= end {
                if !sleeps || !sleep.contains(second) {
                    samples.append(sample(second))
                }
                second += pace(second)
            }
            return samples
        }

        /// The two raw reads across the boundary were seen together before the provider trimmed its ring.
        func tail(from start: Int, sleeping: Bool) async -> HistoryTail {
            let now = History.at(1799.75)
            let provider = ScriptedProvider(table: table)
            let lines = [SystemLine.cpuUsage]
            await provider.record([sample(start - pace(start)), sample(start)])
            let prior = await SystemTails.hour(of: lines, from: provider, now: sample(start).time)
            await provider.keepPoints(from: sample(start).time)
            let skip = sleeping ? 301 ..< 1200 : 0 ..< 0
            await provider.record(samples(from: start + pace(start), to: 1799, skipping: skip))
            if sleeping {
                await provider.record(History.gap(301, 1200, .notRunning), of: CPUFacts.source)
            }
            let (tails, _) = await prior.read(lines, from: provider, now: now, due: true)
            let readings = SystemReadings(
                provider: provider, now: now, range: .lastHour, sources: [CPUFacts.source], capabilities: table,
                watches: [CPUFacts.source: MeterWatch(isWatched: true, since: History.at(-3600))],
                lists: nil, showsPartPower: false
            )
            return readings.line(.cpuUsage, tails: tails, from: nil).tail
        }

        /// On longer ranges put the sleep in a whole stored bucket, visible even at hourly resolution.
        func store(_ tier: HistoryResolution, before start: Int, sleeping: Bool) -> StoredHistory {
            let end = tier.bucketStart(containing: History.at(Double(start)))
            let through = History.seconds(end)
            let earlier = sample(start - pace(start)).time
            let buckets = (1 ... 8).reversed().map { offset in
                let time = end.addingTimeInterval(-Double(offset) * tier.interval)
                let content: HistoryBucket.Content = if sleeping, offset == 7 {
                    History.unknown
                } else if time > earlier {
                    .noReadDue
                } else {
                    History.summary(0.3)
                }
                return HistoryBucket(start: time, content: content)
            }
            return History.stored(tier, buckets, through: through)
        }
    }

    static var schedules: [Schedule] {
        (0 ... rules.count).flatMap { index in
            [0.0, 0.35].flatMap { delay in
                [false, true].map { Schedule(index: index, delay: delay, sleeps: $0) }
            }
        }
    }

    /// 64 schedules, two amounts of memory and every applicable store tier. A full hour needs no store.
    @Test(arguments: ChartRange.allCases)
    func `the only breaks in System are scheduled sleeps`(range: ChartRange) async {
        let now = History.at(1799.75)
        let window = range.window(endingAt: now)
        var expected = 0
        var drawn = 0
        var spoken = 0
        for schedule in Self.schedules {
            for start in [0, -1800] {
                let hour = range == .lastHour
                let tail = await schedule.tail(from: start, sleeping: hour && schedule.sleeps)
                let first = HistorySeries.resolution(for: range)
                var tier: HistoryResolution? = first
                while let resolution = tier {
                    let stored = schedule.store(resolution, before: start, sleeping: !hour && schedule.sleeps)
                    let history = HistorySeries(range: range, now: now, unit: .fraction, stored: stored, tail: tail)
                    let metric = VitalMetric(unit: .fraction, availability: .available, series: history.series)
                    let runs = ChartDecimation.lines(of: metric, in: window, columns: 550)
                    let count = schedule.sleeps ? 1 : 0
                    #expect(
                        runs.count == count + 1 && history.note.breaks.count == count,
                        "\(schedule), \(range), \(resolution), memory from \(start)"
                    )
                    expected += count
                    drawn += runs.count - 1
                    spoken += history.note.breaks.count
                    tier = hour && start < 0 ? nil : HistorySeries.coarser(than: resolution)
                }
            }
        }
        #expect(expected == (range == .last24Hours ? 192 : 128))
        #expect(drawn == expected && spoken == expected)
    }

    @MainActor
    @Test func `the dropdown hour and the Glance minute keep their scheduled breaks`() async throws {
        var dropdowns = 0
        var tiles = 0
        for schedule in Self.schedules {
            let world = await DropdownFeedTests.world(table: schedule.table, minute: false)
            let now = History.at(schedule.delay)
            world.clock.set(now)
            await world.provider.record(schedule.samples(from: -3600, to: 0, skipping: -1799 ..< -600))
            await world.feed.open()
            await world.feed.show(.cpu)
            let usage = try #require(DropdownFeedTests.cpu(world.feed)?.user)
            let runs = ChartDecimation.lines(of: usage, in: ChartRange.lastHour.window(endingAt: now), columns: 550)
            #expect(runs.count == (schedule.sleeps ? 2 : 1))
            dropdowns += runs.count - 1
            world.feed.close()
            if schedule.index < Self.rules.count {
                tiles += try await Self.minute(schedule, from: -60)
                if !schedule.sleeps {
                    tiles += try await Self.minute(schedule, from: -30)
                }
            }
        }
        #expect(dropdowns == 32 && tiles == 26)
    }

    @Test func `each source keeps its join as the hour advances`() async {
        let range = ChartRange.lastHour
        let now = History.at(1799.75)
        let later = History.at(1800.75)
        for index in 0 ..< SystemTable.laptop.count {
            let schedule = Schedule(index: index, delay: 0.35, sleeps: true)
            let tail = await schedule.tail(from: 0, sleeping: true)
            let stored = schedule.store(.minute, before: 0, sleeping: false)
            let chart = SystemChart(range: range, now: now, unit: .fraction, stored: stored, tail: tail)
            let series = VitalSeries(
                readInterval: tail.series.readInterval,
                points: tail.series.points + [History.point(1800.35, 0.3)], gaps: tail.series.gaps
            )
            var next = HistoryTail(series: series, rule: schedule.rule)
            next.preceding = tail.preceding
            let start = SystemChart.TailStart(of: next, at: later)
            #expect(chart.stitches(start, startTolerance: next.startTolerance, at: later))
            let drawn = chart.series(tail: next, unit: .fraction, now: later, start: start)
            let full = HistorySeries(range: range, now: later, unit: .fraction, stored: stored, tail: next)
            #expect(drawn == full.series)
            #expect(drawn.lines(in: range.window(endingAt: later), as: .fraction).count == 2)
            #expect(full.note.breaks.count == 1)
        }
    }

    @MainActor
    private static func minute(_ schedule: Schedule, from start: Int) async throws -> Int {
        let world = await DropdownFeedTests.world(table: schedule.table, minute: false)
        let now = History.at(schedule.delay)
        world.clock.set(now)
        let skip = -44 ..< -15
        let missed = schedule.sleeps && stride(from: start, through: 0, by: schedule.pace(start)).contains {
            skip.contains($0)
        }
        await world.provider.record(schedule.samples(from: start, to: 0, skipping: skip))
        if missed {
            await world.provider.record(History.gap(-44, -15, .notRunning), of: CPUFacts.source)
        }
        await world.feed.open()
        let metric = try #require(world.feed.model?.tiles.first.map(GlanceTileText.metrics)?.first)
        let window = DateInterval(start: now.addingTimeInterval(-60), end: now)
        let runs = ChartDecimation.lines(of: metric, in: window, columns: 60)
        #expect(runs.count == (missed ? 2 : 1))
        world.feed.close()
        return runs.count - 1
    }
}
