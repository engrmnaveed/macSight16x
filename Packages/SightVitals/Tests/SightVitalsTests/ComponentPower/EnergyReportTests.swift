// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// What two reports of made-up counters come to. No call, no clock.
struct EnergyReportTests {
    static func cpu(_ value: Int64, _ unit: String? = "mJ") -> ReportedChannel {
        ReportedChannel(name: "CPU Energy", unit: unit, value: value)
    }

    static func neural(_ index: Int, _ value: Int64, _ unit: String? = "mJ") -> ReportedChannel {
        ReportedChannel(name: "ANE\(index)", unit: unit, value: value)
    }

    static func memory(_ index: Int, _ value: Int64, _ unit: String? = "mJ") -> ReportedChannel {
        ReportedChannel(name: "DRAM\(index)", unit: unit, value: value)
    }

    /// The power of one part over five seconds, when it is the sum of as many counters as `whole`: when nothing is
    /// said, of one.
    static func watts(
        _ component: PowerComponent, whole: Int = 1, from earlier: EnergyReport, to later: EnergyReport
    ) -> Observed<Double>? {
        later.readings(of: [component: whole], since: earlier, seconds: 5)[MetricID(component.metric)]
    }

    @Test(arguments: [("mJ", 10000), ("uJ", 10_000_000), ("nJ", 10_000_000_000)] as [(String, Int64)])
    func `ten joules in five seconds are two watts, whatever the counter counts in`(unit: String, tenJoules: Int64) {
        let before = EnergyReport([Self.cpu(7, unit)])
        let after = EnergyReport([Self.cpu(7 + tenJoules, unit)])
        #expect(Self.watts(.cpu, from: before, to: after) == .known(2))
    }

    @Test(arguments: [nil, "", "J", "W", "mj", "MJ", "mJ ", "µJ", "kJ", "events"])
    func `a counter that says it counts in anything else gives no figure`(unit: String?) {
        let odd = EnergyReport([Self.cpu(7, unit), Self.neural(0, 7)])
        #expect(odd.components == [.neural])
        #expect(Self.watts(.cpu, from: odd, to: odd) == .unknown(.notReported))
    }

    /// The counters go on for as long as the Mac runs. Compared as whole numbers, a small change of a large one is not
    /// lost in rounding.
    @Test func `a change is exact however large the counters are`() {
        let before = EnergyReport([Self.memory(0, .max - 5_000_000_001, "nJ")])
        let after = EnergyReport([Self.memory(0, .max - 1, "nJ")])
        #expect(Self.watts(.memory, from: before, to: after) == .known(1))
    }

    @Test func `counters that changed their unit or their names are not compared`() {
        let before = EnergyReport([Self.neural(0, 100), Self.neural(1, 100)])
        for after in [
            [Self.neural(0, 200), Self.neural(1, 200, "uJ")], [Self.neural(0, 200)],
            [Self.neural(0, 200), Self.neural(2, 200)],
            [Self.neural(0, 200), Self.neural(1, 200), Self.neural(2, 200)],
        ].map(EnergyReport.init) {
            #expect(after.components == [.neural])
            #expect(Self.watts(.neural, from: before, to: after) == .unknown(.notReported))
            #expect(!after.follows(before))
        }
    }

    @Test func `a report follows an earlier one when no counter has gone, changed or gone backwards`() {
        let before = EnergyReport([Self.cpu(100), Self.neural(0, 0)])
        #expect(before.follows(before))
        #expect(EnergyReport([Self.cpu(101), Self.neural(0, 0), Self.memory(0, 1)]).follows(before))
        #expect(!EnergyReport([Self.cpu(99), Self.neural(0, 0)]).follows(before))
        #expect(!EnergyReport([Self.cpu(101)]).follows(before))
    }

    @Test func `a part is left out when one of its channels is odd, and the others are not`() {
        for odd in [
            [Self.memory(0, 5), Self.memory(1, -1)], [Self.memory(0, 5), Self.memory(0, 5)],
            [Self.memory(0, 5), Self.memory(1, 5, nil)], [Self.memory(0, 0), Self.memory(1, 0)],
        ] {
            #expect(EnergyReport([Self.cpu(5)] + odd).components == [.cpu])
        }
        // One bank of memory that has counted nothing does not make the other's figure wrong.
        #expect(EnergyReport([Self.memory(0, 5), Self.memory(1, 0)]).components == [.memory])
        // The Neural Engine may not have been used since the Mac started.
        #expect(EnergyReport([Self.neural(0, 0)]).components == [.neural])
    }
}
