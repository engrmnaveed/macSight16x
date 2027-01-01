// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// The GPU source on made-up registry entries. The first test is the rule the project set for undocumented keys
/// (docs/decisions.md #42 A): any class or key but the allowed ones, at any point of the source's life, fails it.
@Suite(.timeLimit(.minutes(10)))
struct GPUSourceTests {
    static let usage = MetricID(GPUMetric.usage)
    static let memory = MetricID(GPUMetric.memoryUsed)
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)
    static let both = SourceCapabilities(coverage: [GPUMetric.usage: .exact, GPUMetric.memoryUsed: .exact])

    /// A key or a class may be asked for only because another is missing, or holds something odd. So the source meets
    /// each key in every such state, in every combination, and everything it asks for on any of those ways is noted.
    @Test func `over its whole life, whatever it finds, the source asks for one class and three keys, and no other`(
    ) async throws {
        let statistics = GPUFixtures.statistics.inEveryState(of: "Device Utilization %", "In use system memory")
            .map(NotingDictionary.init(noting:))
        // Then statistics of the wrong type, none, and no entry: the source loses them, and finds them again.
        let entries = statistics.map { GPUFixtures.entry($0) } + [
            GPUFixtures.entry("text"), NotingDictionary(noting: ["model": "Made-up GPU"]), nil,
            GPUFixtures.entry(statistics[0]),
        ]
        let registry = ScriptedRegistry(nil)
        let source = GPUSource(find: registry.find)
        for _ in 1 ... 2 {
            await source.connect(SourceRequests(of: GPUMetric.source, on: SourceRequestLine()))
            for entry in entries {
                registry.set(entry)
                _ = await source.capabilities()
                _ = try? await source.sample(context: Self.context)
                _ = try await source.readFacts()
            }
        }

        #expect(Set(registry.classes) == ["IOAccelerator"])
        #expect(Set(entries.flatMap { $0?.asked ?? [] }) == ["PerformanceStatistics"])
        #expect(Set(statistics.flatMap(\.asked)) == ["Device Utilization %", "In use system memory"])
        #expect(!entries.contains { $0?.wasWalked == true } && !statistics.contains(where: \.wasWalked))
        // Read through the noting dictionaries, the source still gives both figures.
        #expect(try await source.sample(context: Self.context) == [
            Self.usage: .known(0.37), Self.memory: .known(800_000_000),
        ])
    }

    @Test func `a discarded opening answer cannot supply the next table`() async {
        let clock = ManualClock()
        let registry = ScriptedRegistry(GPUFixtures.entry(), nil)
        let source = GPUSource(find: { name in
            let entry = registry.find(name)
            if registry.classes.count == 1 {
                clock.advance(to: 15.001, waking: false)
            }
            return entry
        })
        var run = await SamplerRun.start([source], watched: [source.id], clock: clock)
        await clock.waitForSleepers(until: [60])
        #expect(await run.sampler.capabilities(of: source.id) == nil)
        clock.advance(to: 60)
        #expect(await run.next(1) == [.capabilitiesChanged(source.id, .unavailable(.interfaceMissing))])
        #expect(registry.classes.count == 4)
        await clock.waitForSleepers(until: [120])
        registry.set(GPUFixtures.entry(["Device Utilization %": 5]))
        clock.advance(to: 120)
        let table = SourceCapabilities(coverage: [GPUMetric.usage: .exact])
        #expect(await run.next(2).first == .capabilitiesChanged(source.id, table))
        await run.stop()
    }

    @Test func `a discarded refresh leaves the published table but clears the source fallback`() async {
        let clock = ManualClock()
        let registry = ScriptedRegistry(GPUFixtures.entry(["Device Utilization %": 5]))
        let source = GPUSource(find: { name in
            let entry = registry.find(name)
            if registry.classes.count == 3 {
                clock.advance(to: 17.001, waking: false)
            }
            return entry
        })
        var run = await SamplerRun.start([source], clock: clock)
        _ = await run.next(2)
        await clock.waitForSleepers(until: [5])
        clock.advance(to: 2)
        registry.set(GPUFixtures.entry())
        await run.sampler.refreshCapabilities(of: source.id)
        await VitalsSamplerLettingGoTests.untilAnswered(run.sampler, of: source.id)
        #expect(await run.sampler.capabilities(of: source.id)?.coverage == [GPUMetric.usage: .exact])
        await run.stop()
        registry.set(nil)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    @Test func `names start with the source's identifier`() {
        #expect(GPUMetric.source.text == "gpu")
        #expect(GPUMetric.usage.text == "gpu.usage")
        #expect(GPUMetric.memoryUsed.text == "gpu.memory.used")
    }

    // MARK: - Values

    @Test(arguments: [(0, 0.0), (1, 0.01), (100, 1.0)])
    func `a percentage is given as a share, and none is a reading`(percent: Int, share: Double) throws {
        let readings = try Self.readings(["Device Utilization %": percent])
        #expect(readings[Self.usage] == .known(share))
        // The table lists memory, and this read did not give it.
        #expect(readings[Self.memory] == .unknown(.notReported))
    }

    @Test(arguments: [-1, 101, 6400, Int.max])
    func `a figure that cannot be a percentage is unknown, not cut to fit`(percent: Int) throws {
        #expect(try Self.readings(["Device Utilization %": percent])[Self.usage] == .unknown(.notReported))
    }

    @Test(arguments: [
        (0, Observed<Double>.known(0)), (8 << 30, .known(8_589_934_592)),
        (-1, .unknown(.notReported)), (8 << 30 + 1, .unknown(.notReported)), (Int.max, .unknown(.notReported)),
    ])
    func `the memory in use is reported from none to all of the Mac's`(
        bytes: Int, expected: Observed<Double>
    ) throws {
        #expect(try Self.readings(["In use system memory": bytes])[Self.memory] == expected)
    }

    /// What these statistics read as, with both metrics covered, on a Mac with 8 GiB of memory.
    static func readings(_ statistics: [String: Any]) throws -> MetricReadings {
        try GPUReadings.readings(
            from: #require(GPUFixtures.statistics(statistics)), coverage: both.coverage, installedMemory: 8 << 30
        )
    }

    @Test func `values of another type are not read`() {
        #expect(GPUFixtures.statistics(["Device Utilization %": "37", "In use system memory": 8.5]) == nil)
        #expect(GPUFixtures.statistics(["Device Utilization %": true]) == nil)
    }

    // MARK: - Capabilities

    @Test func `both metrics are covered on the standard rule`() async throws {
        let source = GPUSource(find: ScriptedRegistry(GPUFixtures.entry()).find)
        let capabilities = await source.capabilities()
        #expect(capabilities == Self.both)
        #expect(capabilities.rule == .standard)
        #expect(try await capabilities.contradictions(in: source.sample(context: Self.context)).isEmpty)
    }

    @Test func `with no entry, no statistics or neither key, the interface is missing and a read fails`() async {
        let missing: [NotingDictionary?] = [
            nil,
            NotingDictionary(noting: ["model": "Made-up GPU"]),
            GPUFixtures.entry("not a dictionary"),
            GPUFixtures.entry(["Renderer Utilization %": 35]),
        ]
        for entry in missing {
            let registry = ScriptedRegistry(entry)
            let source = GPUSource(find: registry.find)
            #expect(await source.capabilities() == .unavailable(.interfaceMissing))
            #expect(registry.classes.count == GPUSource.attempts)
            await #expect(throws: SampleFailure.readFailed) {
                try await source.sample(context: Self.context)
            }
        }
    }

    @Test func `one failed look at launch does not hide the source`() async {
        let source = GPUSource(find: ScriptedRegistry(nil, GPUFixtures.entry()).find)
        #expect(await source.capabilities() == Self.both)
    }

    @Test func `a driver that publishes one key covers one metric`() async throws {
        let source = GPUSource(find: ScriptedRegistry(GPUFixtures.entry(["Device Utilization %": 5])).find)
        let capabilities = await source.capabilities()
        #expect(capabilities.coverage == [GPUMetric.usage: .exact])
        #expect(try await source.sample(context: Self.context) == [Self.usage: .known(0.05)])
    }

    @Test func `a key that appears later is left out until the source is asked again`() async throws {
        let registry = ScriptedRegistry(GPUFixtures.entry(["Device Utilization %": 5]))
        let source = GPUSource(find: registry.find)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: GPUMetric.source, on: line))
        _ = await source.capabilities()

        registry.set(GPUFixtures.entry())
        #expect(try await source.sample(context: Self.context) == [Self.usage: .known(0.37)])
        #expect(line.take().capabilitiesChanged == [GPUMetric.source])

        #expect(await source.capabilities() == Self.both)
        #expect(try await source.sample(context: Self.context)[Self.memory] == .known(800_000_000))
        #expect(line.take().capabilitiesChanged.isEmpty)
    }

    @Test func `once found, statistics that go missing leave the answer standing until a new run`() async {
        let registry = ScriptedRegistry(GPUFixtures.entry())
        let source = GPUSource(find: registry.find)
        await source.connect(SourceRequests(of: GPUMetric.source, on: SourceRequestLine()))
        _ = await source.capabilities()
        registry.set(nil)
        #expect(await source.capabilities() == Self.both)

        await source.connect(SourceRequests(of: GPUMetric.source, on: SourceRequestLine()))
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
    }

    // MARK: - In a sampler

    @Test func `a read that finds nothing is a gap, and the next one goes on`() async {
        let registry = ScriptedRegistry(GPUFixtures.entry())
        var run = await SamplerRun.start([GPUSource(find: registry.find)], watched: [GPUMetric.source])
        #expect(await run.next(2).first == .capabilitiesChanged(GPUMetric.source, Self.both))

        await run.clock.waitForSleepers(until: [1])
        registry.set(nil)
        run.clock.advance(to: 1)
        await run.untilFailed(GPUMetric.source, at: 1)

        await run.clock.waitForSleepers(until: [2])
        registry.set(GPUFixtures.entry())
        run.clock.advance(to: 2)
        #expect(await run.next(1) == [
            .missed(GPUMetric.source, VitalsSamplerTests.gap(run.clock, 1, 2, .sourceFailed)),
        ])
        #expect(await BatterySamplerTests.samples(run.next(1)).first?.readings[Self.usage] == .known(0.37))
        await run.stop()
    }

    @Test func `statistics missing at launch are found at the minute, without a restart`() async {
        let registry = ScriptedRegistry(nil)
        var run = await SamplerRun.start([GPUSource(find: registry.find)], watched: [GPUMetric.source])
        #expect(await run.next(1) == [.capabilitiesChanged(GPUMetric.source, .unavailable(.interfaceMissing))])

        await run.clock.waitForSleepers(until: [60])
        registry.set(GPUFixtures.entry())
        run.clock.advance(to: 60)
        let found = await run.next(2)
        #expect(found.first == .capabilitiesChanged(GPUMetric.source, Self.both))
        #expect(BatterySamplerTests.samples(found).first?.time == run.clock.date(60))
        await run.stop()
    }

    // MARK: - This Mac

    /// Asserts only what holds on every Mac, including the virtual one in continuous integration, whose GPU may publish
    /// no statistics, and prints nothing.
    @Test func `this Mac's GPU reads as honest figures, or not at all`() async throws {
        let source = GPUSource()
        let capabilities = await source.capabilities()
        guard capabilities.isAvailable else {
            #expect(capabilities == .unavailable(.interfaceMissing))
            return
        }
        let readings = try await source.sample(context: Self.context)
        #expect(!readings.isEmpty)
        #expect(capabilities.contradictions(in: readings).isEmpty)
        if case let .known(share)? = readings[Self.usage] {
            #expect((0 ... 1).contains(share))
        }
        if case let .known(bytes)? = readings[Self.memory] {
            #expect(bytes >= 0 && bytes <= Double(ProcessInfo.processInfo.physicalMemory))
        }
    }
}
