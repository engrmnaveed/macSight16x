// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

struct CPUUsageTests {
    typealias Fixture = CPUFixtures

    static let withoutLevels = CPUSource.capabilities(givesLevels: false)
    static let withLevels = CPUSource.capabilities(givesLevels: true)

    /// Two cores, read once and then a second later.
    static let before = Fixture.snapshot([Fixture.ticks(100, 50, 850), Fixture.ticks(500, 400, 3000)])
    static let after = Fixture.snapshot([Fixture.ticks(160, 70, 870), Fixture.ticks(510, 410, 3080)])

    @Test func `the first read gives no usage, but gives the load averages`() {
        let readings = Fixture.readings(from: nil, to: Self.after, context: Fixture.first)

        #expect(Fixture.group(readings, .machine) == Fixture.unknownGroup)
        #expect(Fixture.group(readings, .core, .index(0)) == Fixture.unknownGroup)
        #expect(Fixture.group(readings, .core, .index(1)) == Fixture.unknownGroup)
        #expect(readings[MetricID(CPUMetric.loadOneMinute)] == .known(2.5))
        #expect(readings[MetricID(CPUMetric.loadFiveMinutes)] == .known(3))
        #expect(readings[MetricID(CPUMetric.loadFifteenMinutes)] == .known(2.75))
        #expect(readings.count == 3 + 3 * 2 + 3)
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test(arguments: [
        Fixture.afterHole,
        Fixture.first,
        SampleContext(time: Fixture.date, sincePrevious: .seconds(1), isContinuous: false),
    ])
    func `a hole before the read gives no usage, even with a previous read`(context: SampleContext) {
        let readings = Fixture.readings(from: Self.before, to: Self.after, context: context)

        #expect(Fixture.group(readings, .machine) == Fixture.unknownGroup)
        #expect(Fixture.group(readings, .core, .index(0)) == Fixture.unknownGroup)
        #expect(Fixture.group(readings, .core, .index(1)) == Fixture.unknownGroup)
        #expect(readings[MetricID(CPUMetric.loadOneMinute)] == .known(2.5))
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `shares are the change in ticks between two reads`() {
        let readings = Fixture.readings(from: Self.before, to: Self.after)

        // Core 0 moved 60 user, 20 system, 20 idle; core 1 moved 10, 10, 80. Usage, user, system:
        #expect(Fixture.close(Fixture.shares(readings, .core, .index(0)), [0.8, 0.6, 0.2]))
        #expect(Fixture.close(Fixture.shares(readings, .core, .index(1)), [0.2, 0.1, 0.1]))
        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.5, 0.35, 0.15]))
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a counter that wrapped counts the ticks across the wrap`() {
        let before = Fixture.snapshot([Fixture.ticks(UInt32.max - 9, 4_000_000_000, UInt32.max)])
        let after = Fixture.snapshot([Fixture.ticks(30, 4_000_000_010, 49)])
        let readings = Fixture.readings(from: before, to: after)

        // 40 user ticks across the wrap, 10 system, 50 idle (also across the wrap): 100 in all.
        #expect(Fixture.close(Fixture.shares(readings, .core, .index(0)), [0.5, 0.4, 0.1]))
        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.5, 0.4, 0.1]))
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a counter that went backwards gives no figure for its core or the machine`() {
        let after = Fixture.snapshot([Fixture.ticks(90, 70, 870), Fixture.ticks(510, 410, 3080)])
        let readings = Fixture.readings(from: Self.before, to: after)

        #expect(Fixture.group(readings, .core, .index(0)) == Fixture.unknownGroup)
        #expect(Fixture.close(Fixture.shares(readings, .core, .index(1)), [0.2, 0.1, 0.1]))
        #expect(Fixture.group(readings, .machine) == Fixture.unknownGroup)
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a core whose counters did not move has no figure, and the machine is the rest`() {
        let after = Fixture.snapshot([Self.before.cores[0], Fixture.ticks(510, 410, 3080)])
        let readings = Fixture.readings(from: Self.before, to: after)

        #expect(Fixture.group(readings, .core, .index(0)) == Fixture.unknownGroup)
        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.2, 0.1, 0.1]))
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test(arguments: [1, 3])
    func `a change in the number of cores gives no usage`(cores: Int) {
        let after = Fixture.snapshot(Array(repeating: Fixture.ticks(600, 600, 6000), count: cores))
        let readings = Fixture.readings(from: Self.before, to: after, layout: CoreLayout(levelOfCore: [0, 0]))

        #expect(Fixture.group(readings, .machine) == Fixture.unknownGroup)
        for core in 0 ..< cores {
            #expect(Fixture.group(readings, .core, .index(core)) == Fixture.unknownGroup)
        }
        // A core the system no longer lists has no reading at all.
        #expect(Fixture.group(readings, .core, .index(cores)) == [nil, nil, nil])
        #expect(Fixture.group(readings, .level, .index(0)) == Fixture.unknownGroup)
        #expect(Self.withLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a core that read ahead has no figure, nor has the machine`() {
        // Five cores each move 100 ticks; core 2's idle counter read 40 ticks ahead.
        let before = Fixture.snapshot(Array(repeating: Fixture.ticks(1000, 1000, 1000), count: 5))
        var cores = Array(repeating: Fixture.ticks(1050, 1010, 1040), count: 5)
        cores[2] = Fixture.ticks(1050, 1010, 1080)
        let readings = Fixture.readings(from: before, to: Fixture.snapshot(cores))

        #expect(Fixture.group(readings, .core, .index(2)) == Fixture.unknownGroup)
        #expect(Fixture.close(Fixture.shares(readings, .core, .index(0)), [0.6, 0.5, 0.1]))
        #expect(Fixture.group(readings, .machine) == Fixture.unknownGroup)
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a core within the band of the median keeps its figure`() {
        // 100 ticks a core, with cores 1 and 3 nine ticks off: inside 8 + 1% of 100.
        let before = Fixture.snapshot(Array(repeating: Fixture.ticks(1000, 1000, 1000), count: 5))
        var cores = Array(repeating: Fixture.ticks(1050, 1010, 1040), count: 5)
        cores[1] = Fixture.ticks(1050, 1010, 1049)
        cores[3] = Fixture.ticks(1050, 1010, 1031)
        let readings = Fixture.readings(from: before, to: Fixture.snapshot(cores))

        #expect(Fixture.shares(readings, .core, .index(1)) != nil)
        #expect(Fixture.shares(readings, .core, .index(3)) != nil)
        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.6, 0.5, 0.1]))
    }

    @Test func `a sleep inside the interval stops every core alike, and the shares stand`() {
        // A one-second read whose cores counted only half a second: every core moved 50 ticks.
        let before = Fixture.snapshot(Array(repeating: Fixture.ticks(1000, 1000, 1000), count: 4))
        let after = Fixture.snapshot(Array(repeating: Fixture.ticks(1020, 1005, 1025), count: 4))
        let readings = Fixture.readings(from: before, to: after)

        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.5, 0.4, 0.1]))
        #expect(Fixture.close(Fixture.shares(readings, .core, .index(3)), [0.5, 0.4, 0.1]))
    }

    @Test(arguments: [(TickDelta?).none, TickDelta(user: 50, system: 10, idle: 80, nice: 0)])
    func `with two cores apart, neither has a figure`(second: TickDelta?) {
        let first = TickDelta(user: 50, system: 10, idle: 40, nice: 0)
        let checked = CPUUsage.withoutStrays([first, second])
        // With the second core missing there is nothing to compare with; 100 against 140 is too far apart to tell.
        #expect(checked == (second == nil ? [first, nil] : [nil, nil]))
    }

    @Test func `a core that did not move is neither checked nor part of the median`() {
        let moved = TickDelta(user: 50, system: 10, idle: 40, nice: 0)
        let checked = CPUUsage.withoutStrays([moved, .zero, moved, .zero])
        #expect(checked == [moved, .zero, moved, .zero])
    }

    @Test func `nice time counts as user time`() {
        let before = Fixture.snapshot([Fixture.ticks(100, 100, 100, 100)])
        let after = Fixture.snapshot([Fixture.ticks(130, 110, 150, 110)])
        let readings = Fixture.readings(from: before, to: after)

        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.5, 0.4, 0.1]))
    }

    @Test func `with one level, there is one group and it is the whole machine`() {
        let layout = CoreLayout.documented(levelCount: 1, coreCount: 2)
        let readings = Fixture.readings(from: Self.before, to: Self.after, layout: layout)

        #expect(Fixture.close(Fixture.shares(readings, .level, .index(0)), [0.5, 0.35, 0.15]))
        #expect(Fixture.group(readings, .level, .index(1)) == [nil, nil, nil])
        #expect(readings.count == 3 + 3 * 2 + 3 + 3)
        #expect(Self.withLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `with one level, the first read gives one unknown group`() {
        let layout = CoreLayout.documented(levelCount: 1, coreCount: 2)
        let readings = Fixture.readings(from: nil, to: Self.after, context: Fixture.first, layout: layout)

        #expect(Fixture.group(readings, .level, .index(0)) == Fixture.unknownGroup)
        #expect(Fixture.group(readings, .level, .index(1)) == [nil, nil, nil])
        #expect(Self.withLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `levels add up to the machine, weighted by their cores`() {
        // Three cores of level 1 listed first, then two of level 0, as on a Mac whose fastest cores come last.
        let before = Fixture.snapshot(Array(repeating: Fixture.ticks(1000, 1000, 1000), count: 5))
        let after = Fixture.snapshot([
            Fixture.ticks(1010, 1005, 1085),
            Fixture.ticks(1020, 1010, 1070),
            Fixture.ticks(1000, 1000, 1100),
            Fixture.ticks(1090, 1010, 1000),
            Fixture.ticks(1060, 1020, 1020),
        ])
        let layout = CoreLayout(levelOfCore: [1, 1, 1, 0, 0])
        let readings = Fixture.readings(from: before, to: after, layout: layout)

        let fast = Fixture.shares(readings, .level, .index(0))
        let slow = Fixture.shares(readings, .level, .index(1))
        let machine = Fixture.shares(readings, .machine)
        #expect(Fixture.close(fast, [0.9, 0.75, 0.15]))
        #expect(Fixture.close(slow, [0.15, 0.1, 0.05]))
        for state in 0 ..< 3 {
            let weighted = ((fast?[state] ?? .nan) * 2 + (slow?[state] ?? .nan) * 3) / 5
            #expect(abs(weighted - (machine?[state] ?? .nan)) < 1e-12)
        }
        #expect(Self.withLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a level that holds a core with no figure has no figure`() {
        let before = Fixture.snapshot(Array(repeating: Fixture.ticks(1000, 1000, 1000), count: 3))
        let after = Fixture.snapshot([
            Fixture.ticks(1010, 1010, 1080),
            Fixture.ticks(900, 1010, 1080),
            Fixture.ticks(1050, 1010, 1040),
        ])
        let readings = Fixture.readings(from: before, to: after, layout: CoreLayout(levelOfCore: [1, 1, 0]))

        #expect(Fixture.group(readings, .level, .index(1)) == Fixture.unknownGroup)
        #expect(Fixture.close(Fixture.shares(readings, .level, .index(0)), [0.6, 0.5, 0.1]))
        #expect(Self.withLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a layout for another number of cores leaves every level unknown`() {
        let readings = Fixture.readings(from: Self.before, to: Self.after, layout: CoreLayout(levelOfCore: [1, 1, 0]))

        #expect(Fixture.group(readings, .level, .index(0)) == Fixture.unknownGroup)
        #expect(Fixture.group(readings, .level, .index(1)) == Fixture.unknownGroup)
        #expect(Fixture.close(Fixture.shares(readings, .machine), [0.5, 0.35, 0.15]))
        #expect(Self.withLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `a load average the call did not return is unknown`() {
        let loads = LoadAverages(oneMinute: .known(0.5), fiveMinutes: .unknown(.notReported), fifteenMinutes: .known(0))
        let readings = Fixture.readings(from: nil, to: Fixture.snapshot(Self.after.cores, loads: loads))

        #expect(readings[MetricID(CPUMetric.loadOneMinute)] == .known(0.5))
        #expect(readings[MetricID(CPUMetric.loadFiveMinutes)] == .unknown(.notReported))
        #expect(readings[MetricID(CPUMetric.loadFifteenMinutes)] == .known(0))
        #expect(Self.withoutLevels.contradictions(in: readings).isEmpty)
    }

    @Test func `no level is read without a layout`() {
        let readings = Fixture.readings(from: Self.before, to: Self.after, layout: nil)

        #expect(!readings.keys.contains { CPUUsage.Names.level.all.contains($0.name) })
    }
}
