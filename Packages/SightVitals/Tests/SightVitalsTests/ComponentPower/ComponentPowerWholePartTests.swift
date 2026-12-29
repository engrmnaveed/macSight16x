// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// A part can be the sum of several counters, as the memory is on a Mac with several banks of it. Without one of them
/// the sum of the rest is a smaller figure under the same name, so the part is unknown until it is whole again, and the
/// source looks for the rest while someone still watches.
@Suite(.timeLimit(.minutes(10)))
struct ComponentPowerWholePartTests {
    typealias Source = ComponentPowerSourceTests

    /// What one read gave, and whether the source asked to be asked again.
    struct Read: Equatable {
        var readings: MetricReadings
        var asks = false
    }

    /// The figures over five seconds, with those of `part` unknown.
    static func without(_ part: MetricID) -> MetricReadings {
        var readings = Source.readings
        readings[part] = Source.unknown
        return readings
    }

    /// Reads every five seconds, as the sampler does while someone looks, and asks the source again when it says so.
    /// `beforeLook` and `afterLook` run on either side of that request.
    static func read(
        _ source: ComponentPowerSource, _ line: SourceRequestLine, times: Int,
        beforeLook: () -> Void = {}, afterLook: () -> Void = {}
    ) async throws -> [Read] {
        var reads: [Read] = []
        for _ in 0 ..< times {
            let readings = try await source.sample(context: Source.after(5))
            let asks = !line.take().capabilitiesChanged.isEmpty
            reads.append(Read(readings: readings, asks: asks))
            if asks {
                beforeLook()
                _ = await source.capabilities()
                afterLook()
            }
        }
        return reads
    }

    /// Reads while `part` is not whole: at the first and at every twelfth after it the source asks, and the read after
    /// that is the first on a new subscription.
    static func expected(without part: MetricID, reads: Int) -> [Read] {
        (0 ..< reads).map { index in
            switch index % 12 {
            case 0: Read(readings: without(part), asks: true)
            case 1: Read(readings: Source.allUnknown)
            default: Read(readings: without(part))
            }
        }
    }

    @Test(arguments: [("DRAM0", Source.memory), ("DRAM1", Source.memory), ("ANE0", Source.neural)])
    func `a part that lost one of its counters is unknown at every read, and never the sum of the rest`(
        counter: String, part: MetricID
    ) async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, line) = try await Source.begun(reports)
        reports.change(counter) { $0.group = "Made-up Group" }
        let reads = try await Self.read(source, line, times: 30)
        #expect(reads == Self.expected(without: part, reads: 30))
        #expect(reports.asked.subscriptions.count == 4)
        // One look is no proof that it is gone for good, so the part stays covered.
        #expect(await source.capabilities() == Source.every)
    }

    @Test func `a counter that comes back is found within a minute, while someone still looks`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, line) = try await Source.begun(reports)
        reports.change("DRAM1") { $0.group = "Made-up Group" }
        #expect(try await Self.read(source, line, times: 5) == Self.expected(without: Source.memory, reads: 5))

        reports.change("DRAM1") { $0.group = PowerFixtures.group }
        let after = try await Self.read(source, line, times: 30)
        // The subscription there is was made without it, and shows it no more than before.
        #expect(Array(after[..<7]) == Array(repeating: Read(readings: Self.without(Source.memory)), count: 7))
        #expect(after[7] == Read(readings: Self.without(Source.memory), asks: true))
        #expect(after[8] == Read(readings: Source.allUnknown))
        #expect(Array(after[9...]) == Array(repeating: Read(readings: Source.readings), count: 21))
        #expect(reports.asked.subscriptions.count == 3)
    }

    /// Such a part would have a source that asks at once every time look again at every other read, for good.
    @Test func `a part in the first report of a subscription and in no later one is looked for once a minute`(
    ) async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, line) = try await Source.begun(reports)
        func move(to group: String) {
            for name in ["ANE0", "ANE1"] {
                reports.change(name) { $0.group = group }
            }
        }
        move(to: "Made-up Group")
        let reads = try await Self.read(
            source, line, times: 30,
            beforeLook: { move(to: PowerFixtures.group) }, afterLook: { move(to: "Made-up Group") }
        )
        #expect(reads == Self.expected(without: Source.neural, reads: 30))
        // Each held the part when it was made.
        #expect(reports.asked.subscriptions.map(\.count) == [5, 5, 5, 5])
    }

    @Test func `a part whose counters can be used only later is found while someone still looks`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        reports.change("ANE0") { $0.unit = "W" }
        let (source, line) = try await Source.begun(reports)
        let two: MetricReadings = [Source.cpu: .known(10), Source.memory: .known(2)]
        #expect(try await Self.read(source, line, times: 3) == Array(repeating: Read(readings: two), count: 3))

        reports.change("ANE0") { $0.unit = "mJ" }
        #expect(try await Self.read(source, line, times: 3) == [
            Read(readings: two, asks: true), Read(readings: Source.allUnknown), Read(readings: Source.readings),
        ])
        #expect(await source.capabilities() == Source.every)
    }

    /// A look takes from its first report how many counters a part has. The reads after it show the part is larger.
    @Test func `a counter that only the later reports have still counts as one of its part's`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        reports.leaveOutOfFirstReports(["DRAM1"])
        let (source, line) = await Source.connected(reports)
        _ = await source.capabilities()
        _ = try await source.sample(context: Source.first)
        #expect(!line.take().capabilitiesChanged.isEmpty)
        #expect(await source.capabilities() == Source.every)

        // The reads know the whole of it by now, so the source is not asked again for what its look lacked.
        let whole = try await Self.read(source, line, times: 14)
        #expect(whole == [Read(readings: Source.allUnknown)] + Array(
            repeating: Read(readings: Source.readings), count: 13
        ))
        reports.change("DRAM1") { $0.group = "Made-up Group" }
        #expect(try await Self.read(source, line, times: 30) == Self.expected(without: Source.memory, reads: 30))
    }

    /// Its reads fail, so there is no use in waiting for the minute between two requests to be over.
    @Test func `a subscription that gives nothing any more is dropped at once, soon after a request too`(
    ) async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, line) = try await Source.begun(reports)
        reports.change("DRAM1") { $0.group = "Made-up Group" }
        #expect(try await Self.read(source, line, times: 4) == Self.expected(without: Source.memory, reads: 4))
        #expect(reports.asked.subscriptions.count == 2)

        reports.replace(with: [])
        await #expect(throws: SampleFailure.readFailed) {
            try await source.sample(context: Source.after(5))
        }
        #expect(line.take().capabilitiesChanged.isEmpty)
        reports.replace(with: PowerFixtures.all)
        #expect(await source.capabilities() == Source.every)
        #expect(reports.asked.subscriptions.count == 3)
    }

    @Test func `a report gives a part only when it has every counter the part is made of`() {
        typealias Report = EnergyReportTests
        let before = EnergyReport([Report.memory(0, 0), Report.memory(1, 0)].map {
            ReportedChannel(name: $0.name, unit: $0.unit, value: 1)
        })
        let after = EnergyReport([Report.memory(0, 6001), Report.memory(1, 4001)])
        #expect(after.channels == [.memory: 2])
        #expect(Report.watts(.memory, whole: 2, from: before, to: after) == .known(2))
        #expect(Report.watts(.memory, whole: 3, from: before, to: after) == Source.unknown)
        // One more than there were is no reason to give nothing: the part is all there.
        #expect(Report.watts(.memory, whole: 1, from: before, to: after) == .known(2))
        #expect(Report.watts(.cpu, whole: 1, from: before, to: after) == Source.unknown)
    }
}
