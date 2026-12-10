// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The hour as `DemoVitals` serves it: what a source or a metric listed twice comes to, and that every way of reading
/// the hour agrees about it.
struct DemoVitalsTests {
    static let usage = MetricID(CPUMetric.usage)
    static let user = MetricID(CPUMetric.user)
    static let system = MetricID(CPUMetric.system)
    static let used = MetricID(MemoryMetric.used)

    /// A source that reads every second and gives each of `metrics` a constant of its own.
    static func source(_ id: MetricSourceID, _ metrics: [MetricName]) -> DemoSourceVitals {
        DemoSourceVitals(
            id: id,
            capabilities: SourceCapabilities(coverage: SampleVitals.exact(metrics)),
            facts: nil,
            series: metrics.map { DemoSeries($0, constant: Double(id.text.count)) }
        )
    }

    /// The tables of two sources, with the first listed again and one metric listed under both.
    static var repeated: DemoVitals {
        DemoVitals(
            sources: [
                source("cpu", [CPUMetric.usage, CPUMetric.user]),
                source("memory", [MemoryMetric.used, CPUMetric.usage]),
                source("cpu", [CPUMetric.system]),
            ],
            now: Day.now
        )
    }

    @Test func `a source listed twice is served once, and the first is kept`() {
        let vitals = Self.repeated
        #expect(vitals.sources.map(\.id) == ["cpu", "memory"])
        #expect(Set(vitals.capabilities.keys) == ["cpu", "memory"])
        #expect(vitals.source("cpu")?.series.map(\.id) == [Self.usage, Self.user])
        #expect(vitals.series(Self.system) == nil)
    }

    @Test func `a metric listed under two sources is served under the first only`() throws {
        let vitals = Self.repeated
        #expect(vitals.source("memory")?.series.map(\.id) == [Self.used])
        #expect(try #require(vitals.series(Self.usage)).source.id == "cpu")
        #expect(try #require(vitals.series(Self.used)).source.id == "memory")
    }

    @Test func `the reads, the samples and the metrics of a source agree about what is served`() throws {
        let vitals = Self.repeated
        let reads = vitals.reads(after: Day.now.addingTimeInterval(-3))
        // Each source is read once a second: the two seconds before now and now itself.
        #expect(reads.map(\.source) == [0, 1, 0, 1, 0, 1])
        #expect(reads.map(\.secondsBeforeNow) == [2, 2, 1, 1, 0, 0])

        var sampled: [MetricID] = []
        for read in reads where read.secondsBeforeNow == 0 {
            let sample = vitals.sample(of: vitals.sources[read.source], secondsBeforeNow: 0)
            sampled += sample.readings.keys
            for metric in sample.readings.keys {
                #expect(try #require(vitals.series(metric)).source.id == sample.source)
            }
        }
        #expect(sampled.count == Set(sampled).count, "A metric is in the samples of two sources")
        #expect(Set(sampled) == [Self.usage, Self.user, Self.used])
        for source in vitals.sources {
            #expect(Set(source.readings(secondsBeforeNow: 0).keys) == Set(source.series.map(\.id)))
        }
    }

    @Test func `a provider of a repeated table gives each metric to the source that serves it`() async {
        let clock = DemoClock(start: Day.now)
        let provider = DemoVitalsProvider(vitals: Self.repeated, clock: clock)
        #expect(await provider.metrics(of: "cpu") == [Self.usage, Self.user])
        #expect(await provider.metrics(of: "memory") == [Self.used])
        #expect(await provider.latestSample(of: "cpu")?.readings.keys.contains(Self.usage) == true)
        #expect(await provider.latestSample(of: "memory")?.readings.keys.contains(Self.usage) == false)
        #expect(await provider.latest(of: Self.usage)?.value == .known(3))
        #expect(await provider.points(of: Self.usage, last: 5).count == 5)
    }
}
