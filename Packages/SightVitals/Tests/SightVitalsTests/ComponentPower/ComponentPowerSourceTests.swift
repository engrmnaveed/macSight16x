// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The component power source on made-up counters. The first test is the rule the project set for this interface
/// (docs/decisions.md #42 D and E): another group than the one allowed, or a channel that belongs to no part, fails it,
/// at any point of the source's life.
@Suite(.timeLimit(.minutes(10)))
struct ComponentPowerSourceTests {
    static let cpu = MetricID(ComponentPowerMetric.cpu)
    static let neural = MetricID(ComponentPowerMetric.neural)
    static let memory = MetricID(ComponentPowerMetric.memory)
    static let every = SourceCapabilities(
        coverage: [
            ComponentPowerMetric.cpu: .exact, ComponentPowerMetric.neural: .exact, ComponentPowerMetric.memory: .exact,
        ],
        rule: ComponentPowerSource.rule
    )
    static let unknown = Observed<Double>.unknown(.notReported)
    static let allUnknown: MetricReadings = [cpu: unknown, neural: unknown, memory: unknown]
    /// What the made-up counters come to over five seconds.
    static let readings: MetricReadings = [cpu: .known(10), neural: .known(1), memory: .known(2)]

    /// The names a subscription may hold on the made-up Mac, written out: not worked out from the source's own table.
    static let allowed = ["CPU Energy", "ANE0", "ANE1", "DRAM0", "DRAM1"]

    /// The first read after something came between, and one this many seconds after the read before it.
    static let first = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)
    static func after(_ seconds: Double) -> SampleContext {
        SampleContext(time: .now, sincePrevious: .seconds(seconds), isContinuous: true)
    }

    /// A source in a new run, and the line it asks its sampler on.
    static func connected(
        _ reports: ScriptedReports
    ) async -> (source: ComponentPowerSource, line: SourceRequestLine) {
        let source = ComponentPowerSource(subscribe: reports.subscribe)
        let line = SourceRequestLine()
        await source.connect(SourceRequests(of: ComponentPowerMetric.source, on: line))
        return (source, line)
    }

    /// A source that has found its counters and read them once, so that the next read gives figures.
    static func begun(
        _ reports: ScriptedReports
    ) async throws -> (source: ComponentPowerSource, line: SourceRequestLine) {
        let (source, line) = await connected(reports)
        _ = await source.capabilities()
        _ = try await source.sample(context: first)
        return (source, line)
    }

    // MARK: - What is asked for

    @Test func `over its whole life, whatever it finds, the source subscribes to the parts' channels only`(
    ) async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let source = ComponentPowerSource(subscribe: reports.subscribe)
        #expect(PowerFixtures.everyState.count == 237)
        var failures: Set<SampleFailure> = []
        // First one run through every state, so that each comes as a change; then a new run for each.
        for isNewRunForEach in [false, true] {
            await source.connect(SourceRequests(of: ComponentPowerMetric.source, on: SourceRequestLine()))
            for (index, state) in PowerFixtures.everyState.enumerated() {
                if isNewRunForEach {
                    await source.connect(SourceRequests(of: ComponentPowerMetric.source, on: SourceRequestLine()))
                }
                reports.replace(with: state)
                await failures.formUnion(Self.askEverything(of: source))
                guard index.isMultiple(of: 7) else { continue }
                await source.letGo()
                await failures.formUnion(Self.askEverything(of: source))
            }
            // The library goes away, or answers nothing, and comes back.
            reports.replace(with: PowerFixtures.all)
            for refusal in [ReportFailure.noLibrary, .noChannels, .refused] {
                reports.refuse(refusal)
                await source.letGo()
                await failures.formUnion(Self.askEverything(of: source))
                reports.refuse(nil)
                await failures.formUnion(Self.askEverything(of: source))
                reports.setMakesReports(false)
                await failures.formUnion(Self.askEverything(of: source))
                reports.setMakesReports(true)
                await failures.formUnion(Self.askEverything(of: source))
            }
        }

        let asked = reports.asked
        #expect(Set(asked.groups) == ["Energy Model"])
        #expect(asked.wanted == Set(Self.allowed))
        #expect(Set(asked.subscriptions.joined()) == Set(Self.allowed))
        // Whatever went wrong, a read never said that the source is unavailable: README.md rule 18 says why.
        #expect(failures == [.readFailed])
        // Asked for nothing else, the source still gives every figure.
        _ = try await source.sample(context: Self.first)
        #expect(try await source.sample(context: Self.after(5)) == Self.readings)
    }

    /// Reads, asks for the capabilities, reads twice more and asks for the facts. Returns how reads failed.
    static func askEverything(of source: ComponentPowerSource) async -> Set<SampleFailure> {
        var failures: Set<SampleFailure> = []
        func read(_ context: SampleContext) async {
            do throws(SampleFailure) {
                let readings = try await source.sample(context: context)
                #expect(every.contradictions(in: readings).isEmpty)
            } catch {
                failures.insert(error)
            }
        }
        await read(after(5))
        _ = await source.capabilities()
        await read(first)
        await read(after(5))
        _ = try? await source.readFacts()
        return failures
    }

    @Test func `names start with the source's identifier, and none is the GPU's`() {
        #expect(ComponentPowerMetric.source.text == "component.power")
        #expect(Self.every.coverage.keys.map(\.text).sorted() == [
            "component.power.cpu", "component.power.memory", "component.power.neural",
        ])
    }

    @Test(arguments: PowerFixtures.others.filter { $0.group == PowerFixtures.group }.map(\.name))
    func `a channel whose name is not in the table belongs to no part`(name: String) {
        #expect(PowerComponent(channelNamed: name) == nil)
    }

    @Test func `a channel whose name is in the table belongs to one part`() {
        #expect(PowerComponent(channelNamed: "CPU Energy") == .cpu)
        #expect(PowerComponent(channelNamed: "ANE0") == .neural)
        #expect(PowerComponent(channelNamed: "ANE12") == .neural)
        #expect(PowerComponent(channelNamed: "DRAM0") == .memory)
        #expect(PowerComponent(channelNamed: "DRAM1") == .memory)
    }

    // MARK: - Capabilities

    @Test func `the parts are covered, every five seconds while watched and not read otherwise`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = await Self.connected(reports)
        #expect(source.isUsedOnlyWhileWatched)
        let capabilities = await source.capabilities()
        #expect(capabilities == Self.every)
        #expect(capabilities.rule.whileWatched == .seconds(5))
        #expect(capabilities.rule.otherwise == nil)
        // One look was enough, and one subscription holds every channel.
        #expect(reports.asked.subscriptions == [Self.allowed])
        // Every counter had moved by the second report, so it made no third.
        #expect(reports.asked.reports == 2)
        _ = try await source.sample(context: Self.first)
        #expect(reports.asked.reports == 3)
    }

    @Test func `a part without counters is not covered, and the others are`() async throws {
        let reports = ScriptedReports(PowerFixtures.others + PowerFixtures.cpu)
        let (source, line) = try await Self.begun(reports)
        #expect(await source.capabilities().coverage == [ComponentPowerMetric.cpu: .exact])
        #expect(try await source.sample(context: Self.after(5)) == [Self.cpu: .known(10)])
        #expect(reports.asked.subscriptions == [["CPU Energy"]])
        // That it is missing is no trouble, and no reason to look again.
        #expect(line.take().isEmpty)
    }

    static let withoutFigures: [[MadeUpChannel]] = [
        [], PowerFixtures.others, PowerFixtures.cpu.map { MadeUpChannel(name: $0.name, unit: "W") },
        PowerFixtures.cpu + PowerFixtures.cpu, [MadeUpChannel(name: "CPU Energy", value: 0)],
        [MadeUpChannel(name: "DRAM0", value: -1)],
    ]

    @Test(arguments: withoutFigures)
    func `without a counter that can be used, the interface is missing after three looks`(
        channels: [MadeUpChannel]
    ) async {
        let reports = ScriptedReports(channels)
        let source = ComponentPowerSource(subscribe: reports.subscribe)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(reports.asked.groups.count == ComponentPowerSource.attempts)
        await #expect(throws: SampleFailure.readFailed) { try await source.sample(context: Self.first) }
        await reports.untilHeld(0)
    }

    @Test(arguments: [ReportFailure.noLibrary, .noChannels, .refused])
    func `a library that is missing or refuses is a missing interface, and is found once it is there`(
        refusal: ReportFailure
    ) async {
        let reports = ScriptedReports(PowerFixtures.all)
        reports.refuse(refusal)
        let source = ComponentPowerSource(subscribe: reports.subscribe)
        #expect(await source.capabilities() == .unavailable(.interfaceMissing))
        #expect(reports.asked.reports == 0)
        reports.refuse(nil)
        #expect(await source.capabilities() == Self.every)
    }

    @Test func `while there is a subscription, a request repeats the answer and asks for nothing`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = try await Self.begun(reports)
        let before = reports.asked.reports
        #expect(await source.capabilities() == Self.every)
        #expect(reports.asked.subscriptions.count == 1)
        #expect(reports.asked.reports == before)
        // The request did not break the line between two reads.
        #expect(try await source.sample(context: Self.after(5)) == Self.readings)
    }
}
