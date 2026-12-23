// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// The demo vitals on the demo clock: what a screen reads at each time, and what a subscriber receives.
struct DemoVitalsProviderTests {
    static let usage = MetricID(CPUMetric.usage)
    static let charge = MetricID(BatteryMetric.charge)

    // MARK: - Reading at a time

    @Test func `at now every source has its whole hour, ending at now`() async throws {
        for (source, interval) in Hour.intervals {
            let sample = try #require(await Hour.atNow.latestSample(of: source))
            #expect(sample.time == Day.now)
            #expect(sample.source == source)
            let metrics = await Hour.atNow.metrics(of: source)
            #expect(!metrics.isEmpty)
            #expect(Set(sample.readings.keys) == metrics)
            for metric in metrics {
                let points = await Hour.atNow.points(of: metric, since: .distantPast)
                #expect(points.count == Hour.seconds / interval)
                #expect(points.first?.time == Day.now.addingTimeInterval(TimeInterval(interval - Hour.seconds)))
                #expect(points.last?.time == Day.now)
                #expect(await Hour.atNow.latest(of: metric) == points.last)
            }
        }
    }

    @Test func `before the hour nothing has been read, but the tables and facts are there`() async throws {
        let (provider, _) = Hour.provider(at: Day.scenario.dayStart)
        for source in Hour.intervals.keys {
            #expect(await provider.latestSample(of: source) == nil)
            #expect(await provider.metrics(of: source).isEmpty)
        }
        #expect(await provider.latest(of: Self.usage) == nil)
        #expect(await provider.points(of: Self.usage, last: 10).isEmpty)
        #expect(await provider.capabilities() == Hour.atNow.capabilities())
        #expect(try await provider.facts(CPUFacts.self).knownValue == Hour.facts(CPUFacts.self))
    }

    @Test func `part way through the hour a screen sees the hour so far`() async {
        let (provider, _) = Hour.provider(at: Day.at(9, 32))
        let points = await provider.points(of: Self.usage, since: .distantPast)
        #expect(points.count == 1800)
        #expect(points.first?.time == Day.at(9, 2, 1))
        #expect(points.last?.time == Day.at(9, 32))
        let battery = await provider.points(of: Self.charge, since: .distantPast)
        #expect(battery.count == 360)
        #expect(await provider.latestSample(of: "disk.space")?.time == Day.at(9, 32))
        let between = Hour.provider(at: Day.at(9, 32, 7)).0
        #expect(await between.latestSample(of: "battery")?.time == Day.at(9, 32, 5))
        #expect(await between.latestSample(of: "cpu")?.time == Day.at(9, 32, 7))
    }

    @Test func `the points are those of the whole hour, cut to what the clock has reached`() async {
        let whole = await Hour.atNow.points(of: Self.usage, since: .distantPast)
        let (provider, _) = Hour.provider(at: Day.at(9, 40, 30))
        let part = await provider.points(of: Self.usage, since: .distantPast)
        #expect(part == Array(whole.prefix { $0.time <= Day.at(9, 40, 30) }))
    }

    @Test func `past now nothing new is read and the hour slides away`() async {
        let (provider, clock) = Hour.provider(at: Day.now)
        clock.advance(to: Day.now.addingTimeInterval(1800))
        #expect(await provider.latest(of: Self.usage)?.time == Day.now)
        let points = await provider.points(of: Self.usage, since: .distantPast)
        #expect(points.count == 1800)
        #expect(points.first?.time == Day.at(9, 32, 1))

        clock.advance(to: Day.now.addingTimeInterval(3600))
        #expect(await provider.latest(of: Self.usage) == nil)
        #expect(await provider.latestSample(of: "cpu") == nil)
        #expect(await provider.metrics(of: "cpu").isEmpty)
        #expect(await provider.capabilities() == Hour.atNow.capabilities())
    }

    @Test func `points since a date start at that date`() async {
        let since = await Hour.atNow.points(of: Self.usage, since: Day.at(10, 1))
        #expect(since.count == 61)
        #expect(since.first?.time == Day.at(10, 1))
        let between = await Hour.atNow.points(of: Self.charge, since: Day.at(10, 1, 2))
        #expect(between.map(\.time) == (1 ... 12).map { Day.at(10, 1, $0 * 5) })
        #expect(await Hour.atNow.points(of: Self.usage, since: Day.now.addingTimeInterval(1)).isEmpty)
    }

    @Test func `the last points are the newest, oldest first`() async {
        let whole = await Hour.atNow.points(of: Self.usage, since: .distantPast)
        #expect(await Hour.atNow.points(of: Self.usage, last: 5) == Array(whole.suffix(5)))
        #expect(await Hour.atNow.points(of: Self.usage, last: 10000) == whole)
        #expect(await Hour.atNow.points(of: Self.usage, last: 0).isEmpty)
        #expect(await Hour.atNow.points(of: Self.usage, last: -3).isEmpty)
    }

    @Test func `a metric or source that demo mode does not serve has nothing`() async {
        let unknown = MetricID(CPUMetric.levelUsage, instance: .index(0))
        #expect(await Hour.atNow.latest(of: unknown) == nil)
        #expect(await Hour.atNow.points(of: unknown, since: .distantPast).isEmpty)
        #expect(await Hour.atNow.latestSample(of: "sensors") == nil)
        #expect(await Hour.atNow.metrics(of: "sensors").isEmpty)
        #expect(await Hour.atNow.capabilities(of: "sensors") == nil)
    }

    @Test func `the hour has no gaps`() async {
        for source in Hour.intervals.keys {
            #expect(await Hour.atNow.gaps(of: source, since: .distantPast).isEmpty)
        }
    }

    @Test func `attention changes nothing`() async {
        let (provider, _) = Hour.provider(at: Day.now)
        let before = await provider.points(of: Self.usage, last: 100)
        await provider.setAttention(VitalsAttention(watched: ["cpu"]))
        await provider.setAttention(.background)
        #expect(await provider.points(of: Self.usage, last: 100) == before)
    }

    // MARK: - Facts

    @Test func `every source with facts gives them, and the battery source has none`() async throws {
        #expect(try await Hour.facts(CPUFacts.self).physicalCores == .known(12))
        #expect(try await Hour.facts(MemoryFacts.self).physicalMemory == 24 * 1_073_741_824)
        #expect(try await Hour.facts(NetworkFacts.self).interfaces.count == 2)
        #expect(try await Hour.facts(DiskSpaceFacts.self).volumes.count == 2)
        #expect(try await Hour.facts(DiskIOFacts.self).drives.count == 2)
        #expect(try await Hour.facts(PowerFacts.self) == PowerFacts(hasBattery: true, adapter: nil))
        #expect(await Hour.atNow.facts(OtherFacts.self) == .unknown(.notCovered))
    }

    /// Facts of a source demo mode does not have.
    struct OtherFacts: VitalsFacts {
        static var source: MetricSourceID {
            "sensors"
        }
    }

    // MARK: - Updates

    @Test func `a subscriber receives each read once the clock reaches it, in order`() async {
        let (provider, clock) = Hour.provider(at: Day.at(10, 1))
        let stream = await provider.updates()
        clock.advance(to: Day.at(10, 1, 30))
        clock.advance(to: Day.now)
        clock.finish()
        let samples = await collect(stream).compactMap(\.sample)

        let expected = Hour.intervals.values.reduce(0) { $0 + 60 / $1 }
        #expect(samples.count == expected)
        #expect(samples.map(\.time) == samples.map(\.time).sorted())
        #expect(samples.first?.time == Day.at(10, 1, 1))
        #expect(samples.last?.time == Day.now)
        for sample in samples {
            let same = await provider.points(of: MetricID(CPUMetric.usage), since: sample.time).first
            if sample.source == "cpu" {
                #expect(sample.readings[Self.usage] == same?.value)
            }
        }
    }

    @Test func `a subscriber from before the hour receives its newest reads, in order, once started`() async {
        let session = DemoSession(scenario: Day.scenario)
        let stream = await session.vitals.updates()
        session.start()
        session.clock.finish()
        let samples = await collect(stream).compactMap(\.sample)
        // A subscriber that falls more than the limit behind loses the oldest, as with the sampler.
        #expect(samples.count >= DemoVitalsProvider.updateBufferLimit)
        #expect(samples.map(\.time) == samples.map(\.time).sorted())
        #expect(samples.last?.time == Day.now)
        #expect(samples.count { $0.time == Day.now } == Hour.intervals.count)
    }

    @Test func `a subscriber from now receives nothing more and ends when the demo ends`() async {
        let (provider, clock) = Hour.provider(at: Day.now)
        let stream = await provider.updates()
        clock.advance(to: Day.now.addingTimeInterval(600))
        clock.finish()
        #expect(await collect(stream).isEmpty)
    }

    @Test func `each call returns a new stream`() async {
        let (provider, clock) = Hour.provider(at: Day.at(10, 1, 50))
        let first = await provider.updates()
        let second = await provider.updates()
        clock.advance(to: Day.now)
        clock.finish()
        let firstUpdates = await collect(first)
        #expect(await collect(second) == firstUpdates)
        // Seven sources read every second and the temperatures every other one, disk space at 10:02:00, battery, power
        // and the parts' power at 10:01:55 and 10:02:00.
        let expected = 70 + 5 + 1 + 6
        #expect(firstUpdates.count == expected)
    }
}

extension VitalsUpdate {
    /// The sample a `sampled` update carries.
    var sample: MetricSample? {
        if case let .sampled(sample) = self {
            return sample
        }
        return nil
    }
}
