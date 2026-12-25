// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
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
        await provider.setProcessAttention(Attention(isWatched: true, focus: focus))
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
        #expect(events.dropLast(2).allSatisfy { $0.isAppeared })
        // The day has no signature still to read, so there is no first pass to wait for.
        #expect(events.suffix(2) == [.resynchronized, .firstPassEnded(Day.scenario.dayStart)])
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
            case .resynchronized:
                // The opening's marker, after what was running at midnight and before anything else.
                let atMidnight = Day.scenario.processes.filter { $0.firstSeen <= Day.scenario.dayStart }.map(\.key)
                #expect(running == Set(atMidnight) && exited.isEmpty)
            case let .firstPassEnded(moment):
                #expect(moment == Day.scenario.dayStart && exited.isEmpty)
            case .gap:
                Issue.record("The sample day has no gaps, and no subscriber falls behind")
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
        #expect(ProcessStreamAudit.violations(in: day, capabilities: .demo, personUserID: person, finished: true)
            .isEmpty)

        for start in [Day.at(9, 26, 3), Day.at(9, 40, 7), Day.now] {
            let clock = DemoClock(start: start)
            let stream = DemoProcessProvider(scenario: Day.scenario, clock: clock).events()
            clock.advance(to: Day.now)
            clock.finish()
            let events = await collect(stream)
            #expect(!events.isEmpty)
            #expect(ProcessStreamAudit.violations(in: events, capabilities: .demo, personUserID: person, finished: true)
                .isEmpty)
        }
    }

    @Test func `a stream is what is running, the marker, that the first pass is over, then each later change`() async {
        for start in [Day.scenario.dayStart, Day.at(9, 26, 3), Day.now] {
            let clock = DemoClock(start: start)
            let stream = DemoProcessProvider(scenario: Day.scenario, clock: clock).events()
            clock.advance(to: Day.now)
            clock.finish()
            let records = Day.scenario.processesRunning(at: start)
            let changes = Day.scenario.processChanges.filter { $0.time > start }.map(\.event)
            #expect(await collect(stream) == records + [.resynchronized, .firstPassEnded(start)] + changes)
        }
    }

    @Test func `a stream that starts at any moment of the day keeps the stream contract`() {
        let scenario = Day.scenario
        let moments = Set(scenario.processChanges.map(\.time)).flatMap { time in
            [time.addingTimeInterval(-0.5), time, time.addingTimeInterval(0.5)]
        } + [scenario.dayStart, scenario.now]
        #expect(moments.count > 30)
        for start in moments {
            // What a stream made at `start` reports, without the clock: what is running, then each later change.
            let events = scenario.processesRunning(at: start) + [.resynchronized, .firstPassEnded(start)]
                + scenario.processChanges.filter { $0.time > start }.map(\.event)
            let found = ProcessStreamAudit.violations(
                in: events,
                capabilities: .demo,
                personUserID: DemoScenario.personUserID,
                finished: true
            )
            #expect(found.isEmpty, "from \(start)")
        }
    }

    @Test func `the whole day fits in one subscriber's buffer, so demo mode never falls behind`() async {
        #expect(await Self.wholeDay().count <= ProviderStream.bufferLimit)
    }

    @Test func `the same now gives the same day`() async {
        #expect(await Self.wholeDay(DemoScenario(now: Day.now)) == Self.wholeDay())
    }
}
