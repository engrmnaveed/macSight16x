// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// What the component power source makes of two reads of made-up counters, and which figures it does not believe.
@Suite(.timeLimit(.minutes(10)))
struct ComponentPowerFigureTests {
    typealias Source = ComponentPowerSourceTests

    @Test func `the first read has nothing to compare with, and the next gives watts`() async throws {
        let (source, _) = await Source.connected(ScriptedReports(PowerFixtures.all))
        _ = await source.capabilities()
        #expect(try await source.sample(context: Source.first) == Source.allUnknown)
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
        // Twice the time for the same energy is half the power.
        #expect(try await source.sample(context: Source.after(10)) == [
            Source.cpu: .known(5), Source.neural: .known(0.5), Source.memory: .known(1),
        ])
    }

    @Test func `after a gap there is no figure, never an average across it`() async throws {
        let (source, _) = try await Source.begun(ScriptedReports(PowerFixtures.all))
        let gap = SampleContext(time: .now, sincePrevious: .seconds(60), isContinuous: false)
        #expect(try await source.sample(context: gap) == Source.allUnknown)
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
    }

    /// The sampler reads a source at the next whole second after its answer, and then in its slots, so its first two
    /// reads can be one to four seconds apart.
    @Test func `over less than five seconds there is no figure, and the next read covers all the time`() async throws {
        let (source, _) = try await Source.begun(ScriptedReports(PowerFixtures.all))
        #expect(try await source.sample(context: Source.after(1)) == Source.allUnknown)
        // Two steps of the counters over six seconds.
        #expect(try await source.sample(context: Source.after(5))[Source.cpu] == .known(100.0 / 6))
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
        // A read that comes a little early after one that was late is not too soon.
        #expect(try await source.sample(context: Source.after(4.6)) != Source.allUnknown)
    }

    @Test func `a counter that began anew within those seconds is not compared with what it was`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = try await Source.begun(reports)
        reports.change("CPU Energy") { $0.value = 0 }
        #expect(try await source.sample(context: Source.after(1)) == Source.allUnknown)
        // More than it was at first, so nothing would tell. The figure is for the five seconds since: 1,100 J.
        reports.change("CPU Energy") { $0.value = 1_100_000 }
        #expect(try await source.sample(context: Source.after(5))[Source.cpu] == .known(220))
    }

    /// The highest figure a part is believed to have, and what is just above it, in millijoules over five seconds.
    @Test(arguments: [PowerComponent.cpu: 300.0, .neural: 100, .memory: 100])
    func `a figure a part can have is given as it is, and one it cannot have is unknown, never cut to fit`(
        component: PowerComponent, most: Double
    ) async throws {
        let names: [PowerComponent: String] = [.cpu: "CPU Energy", .neural: "ANE0", .memory: "DRAM0"]
        let name = try #require(names[component])
        let other = component == .neural ? "DRAM0" : "ANE0"
        let reports = ScriptedReports([MadeUpChannel(name: name, step: 1), MadeUpChannel(name: other, step: 5000)])
        let (source, _) = try await Source.begun(reports)
        let expected: KeyValuePairs<Int64, Observed<Double>> = [
            1: .known(0.0002), Int64(most * 5000): .known(most), Int64(most * 5000) + 1: Source.unknown,
            5_000_000_000: Source.unknown, -1: Source.unknown,
        ]
        for (step, figure) in expected {
            reports.change(name) { $0.step = step }
            let readings = try await source.sample(context: Source.after(5))
            #expect(readings[MetricID(component.metric)] == figure, "\(step)")
            // The other part's figure is as good as before.
            #expect(readings.values.contains(.known(1)))
        }
    }

    /// The processor and the memory cannot use nothing while the Mac runs, so their counters have only not moved.
    @Test func `the Neural Engine can use nothing, and the processor and the memory cannot`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = try await Source.begun(reports)
        for name in Source.allowed {
            reports.change(name) { $0.step = 0 }
        }
        #expect(try await source.sample(context: Source.after(5)) == [
            Source.cpu: Source.unknown, Source.neural: .known(0), Source.memory: Source.unknown,
        ])
    }

    @Test func `a part with two counters is their sum, and is unknown when one of them is`() async throws {
        let reports = ScriptedReports(PowerFixtures.all)
        let (source, _) = try await Source.begun(reports)
        #expect(try await source.sample(context: Source.after(5)) == Source.readings)
        reports.change("DRAM1") { $0.value -= 5_000_000_000 }
        // It had counted 9 J, in nanojoules. Put back by five, the next report has it one below the last.
        #expect(try await source.sample(context: Source.after(5)) == [
            Source.cpu: .known(10), Source.neural: .known(1), Source.memory: Source.unknown,
        ])
    }
}
