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

    @Test func `reports the demo capabilities, and takes attention without changing them`() async {
        let provider = DemoProcessProvider(scenario: Day.scenario, clock: DemoClock(start: Day.now))
        #expect(await provider.capabilities() == .demo)

        let focus = Set(Day.scenario.processes.prefix(1).map(\.key))
        #expect(!focus.isEmpty)
        await provider.setAttention(Attention(isWatched: true, focus: focus))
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
            case let .exited(process):
                #expect(running.remove(process.key) != nil)
                exited.insert(process.key)
                #expect(process.exit?.isExact == true)
                // The exit carries the final record.
                #expect(Day.scenario.processes.contains(process))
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

    @Test func `every stream keeps the stream contract, wherever it starts`() async {
        let person = DemoScenario.personUserID
        let day = await Self.wholeDay()
        #expect(ProcessStreamAudit.violations(in: day, capabilities: .demo, personUserID: person).isEmpty)

        for start in [Day.at(9, 26, 3), Day.at(9, 40, 7), Day.now] {
            let clock = DemoClock(start: start)
            let stream = DemoProcessProvider(scenario: Day.scenario, clock: clock).events()
            clock.advance(to: Day.now)
            clock.finish()
            let events = await collect(stream)
            #expect(!events.isEmpty)
            #expect(ProcessStreamAudit.violations(in: events, capabilities: .demo, personUserID: person).isEmpty)
        }
    }

    @Test func `the whole day fits in one subscriber's buffer, so demo mode never falls behind`() async {
        #expect(await Self.wholeDay().count <= ProviderStream.bufferLimit)
    }

    @Test func `the same now gives the same day`() async {
        #expect(await Self.wholeDay(DemoScenario(now: Day.now)) == Self.wholeDay())
    }
}
