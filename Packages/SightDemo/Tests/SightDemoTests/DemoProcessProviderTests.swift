// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
import Testing

struct DemoProcessProviderTests {
    /// The sample day from midnight to "now", as one stream reports it.
    static func wholeDay(_ scenario: DemoScenario = Day.scenario) async -> [ProcessEvent] {
        let clock = DemoClock(start: scenario.dayStart)
        let stream = DemoProcessProvider(scenario: scenario, clock: clock).events()
        clock.advance(to: scenario.now)
        clock.finish()
        return await collect(stream)
    }

    @Test func `reports the demo capabilities`() async {
        let provider = DemoProcessProvider(scenario: Day.scenario, clock: DemoClock(start: Day.now))
        #expect(await provider.capabilities() == .demo)
    }

    @Test func `a stream starts with every process running when it starts`() async {
        let clock = DemoClock(start: Day.scenario.dayStart)
        let stream = DemoProcessProvider(scenario: Day.scenario, clock: clock).events()
        clock.finish()
        let events = await collect(stream)

        let running = Day.scenario.processes.filter { $0.firstSeen <= Day.scenario.dayStart }
        #expect(!running.isEmpty)
        #expect(events.compactMap(\.record).map(\.key) == running.map(\.key))
        #expect(events.allSatisfy { $0.isAppeared })
    }

    @Test func `the day reports each start and exit once, exits exactly`() async {
        var running: Set<ProcessKey> = []
        var exited: Set<ProcessKey> = []
        for event in await Self.wholeDay() {
            switch event {
            case let .appeared(process):
                #expect(running.insert(process.key).inserted)
            case .changed:
                Issue.record("No sample process changes its program")
            case let .exited(key, exit):
                #expect(running.remove(key) != nil)
                exited.insert(key)
                #expect(exit.isExact)
            case .gap:
                Issue.record("The sample day has no gaps")
            }
        }
        let expectedExits = Set(Day.scenario.processes.filter { $0.exit != nil }.map(\.key))
        #expect(exited == expectedExits)
        #expect(!exited.isEmpty)
        #expect(running.union(exited) == Set(Day.scenario.processes.map(\.key)))
    }

    @Test func `every record agrees with the demo capabilities`() async {
        let clock = DemoClock(start: Day.now)
        let opening = DemoProcessProvider(scenario: Day.scenario, clock: clock).events()
        clock.finish()
        let records = await (Self.wholeDay() + collect(opening)).compactMap(\.record) + Day.scenario.processes

        #expect(records.count > Day.scenario.processes.count * 2)
        for record in records {
            let ownedByPerson = Day.whetherOwnedByPerson(record)
            #expect(ProcessCapabilities.demo.contradictions(in: record, ownedByPerson: ownedByPerson).isEmpty)
            #expect(record.source == .demo)
        }
        #expect(records.contains { !Day.whetherOwnedByPerson($0) })
    }

    @Test func `the same now gives the same day`() async {
        #expect(await Self.wholeDay(DemoScenario(now: Day.now)) == Self.wholeDay())
    }
}
