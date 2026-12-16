// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightNet
import Testing

struct DemoConnectionProviderTests {
    /// The sample day from midnight to "now", as one stream reports it.
    static func wholeDay(_ scenario: DemoScenario = Day.scenario) async -> [ConnectionEvent] {
        let clock = DemoClock(start: scenario.dayStart)
        let stream = DemoConnectionProvider(scenario: scenario, clock: clock).events()
        clock.advance(to: scenario.now)
        clock.finish()
        return await collect(stream)
    }

    @Test func `reports the demo capabilities`() async {
        let provider = DemoConnectionProvider(scenario: Day.scenario, clock: DemoClock(start: Day.now))
        #expect(await provider.capabilities() == .demo)

        await provider.setConnectionAttention(Attention(isWatched: true, focus: []))
        #expect(await provider.capabilities() == .demo)
    }

    @Test func `a stream starts with every connection open when it starts`() async {
        let clock = DemoClock(start: Day.now)
        let stream = DemoConnectionProvider(scenario: Day.scenario, clock: clock).events()
        clock.finish()
        let events = await collect(stream)

        let open = Day.scenario.connections.filter { $0.end == nil }
        #expect(!open.isEmpty)
        #expect(events == open.map { .appeared($0) } + [.resynchronized])
    }

    @Test func `after what is open, nothing is reported until the caller moves the clock`() async {
        let start = Day.at(9, 0)
        let openAtStart = Day.scenario.connections.filter {
            $0.firstSeen <= start && ($0.end.map { $0.time > start } ?? true)
        }
        #expect(!openAtStart.isEmpty)

        let clock = DemoClock(start: start)
        let collector = Collector(DemoConnectionProvider(scenario: Day.scenario, clock: clock).events())
        for _ in 0 ..< 100 {
            await Task.yield()
        }
        #expect(collector.events.count <= openAtStart.count + 1)

        clock.advance(to: Day.at(9, 13))
        clock.finish()
        let events = await collector.finished()

        let opening = events.prefix(openAtStart.count)
        #expect(opening.compactMap(\.record).map(\.id) == openAtStart.map(\.id))
        #expect(opening.allSatisfy { $0.isAppeared })
        #expect(events[openAtStart.count] == .resynchronized)
        let later = events.dropFirst(openAtStart.count + 1)
        #expect(!later.isEmpty)
        #expect(later.allSatisfy { $0.time > start && $0.time <= Day.at(9, 13) })
    }

    @Test func `the stream reports changes in time order`() async {
        let events = await Self.wholeDay()
        let times = events.map(\.time)
        #expect(times == times.sorted())
        // Each connection appears, then is reported once more: at its end, with its final record and counts, or
        // when its counts arrive while it is still open at "now". No update comes before an end.
        #expect(events.first == .resynchronized)
        #expect(events.count == Day.scenario.connections.count * 2 + 1)
        #expect(events.contains { $0.isUpdated })
    }

    @Test func `replaying the day leads to the connections as they stand now`() async throws {
        var state: [ConnectionID: ObservedConnection] = [:]
        for event in await Self.wholeDay() {
            switch event {
            case let .appeared(connection):
                #expect(state[connection.id] == nil)
                state[connection.id] = connection
            case let .updated(connection):
                #expect(state[connection.id] != nil)
                state[connection.id] = connection
            case let .ended(connection):
                #expect(state[connection.id]?.end == nil)
                state[connection.id] = connection
            case .resynchronized:
                // The opening's marker: at midnight nothing is open yet.
                #expect(state.isEmpty)
            case .gap:
                Issue.record("The sample day has no gaps, and no subscriber falls behind")
            case .lookedAt:
                Issue.record("Demo mode has exact times, so it has no looks to report")
            }
        }
        for expected in Day.scenario.connections {
            let replayed = try #require(state[expected.id])
            #expect(replayed.bytes == expected.bytes)
            #expect(replayed.end == expected.end)
            #expect(replayed.firstSeen == expected.firstSeen)
            if expected.end != nil {
                // The end carries the final record, its last sighting and counts included.
                #expect(replayed == expected)
            }
        }
        #expect(state.count == Day.scenario.connections.count)
    }

    @Test func `every stream keeps the stream contract, wherever it starts`() async {
        #expect(await ConnectionStreamAudit.violations(in: Self.wholeDay(), capabilities: .demo, finished: true)
            .isEmpty)

        for start in [Day.at(9, 0), Day.at(9, 40, 7), Day.now] {
            let clock = DemoClock(start: start)
            let stream = DemoConnectionProvider(scenario: Day.scenario, clock: clock).events()
            clock.advance(to: Day.now)
            clock.finish()
            let events = await collect(stream)
            #expect(!events.isEmpty)
            #expect(ConnectionStreamAudit.violations(in: events, capabilities: .demo, finished: true).isEmpty)
        }
    }

    @Test func `the marker is all a stream gained: what is open, the marker, then each later change`() async {
        for start in [Day.scenario.dayStart, Day.at(9, 0), Day.at(9, 40, 7), Day.now] {
            let clock = DemoClock(start: start)
            let stream = DemoConnectionProvider(scenario: Day.scenario, clock: clock).events()
            clock.advance(to: Day.now)
            clock.finish()
            let records = Day.scenario.connectionsOpen(at: start)
            let changes = Day.scenario.connectionChanges.filter { $0.time > start }.map(\.event)
            #expect(await collect(stream) == records + [.resynchronized] + changes)
        }
    }

    @Test func `a stream that starts at any moment of the day keeps the stream contract`() {
        let scenario = Day.scenario
        let moments = Set(scenario.connectionChanges.map(\.time)).flatMap { time in
            [time.addingTimeInterval(-0.5), time, time.addingTimeInterval(0.5)]
        } + [scenario.dayStart, scenario.now]
        #expect(moments.count > 1000)
        for start in moments {
            // What a stream made at `start` reports, without the clock: what is open and the marker, then each later
            // change.
            let events = scenario.connectionsOpen(at: start) + [.resynchronized]
                + scenario.connectionChanges.filter { $0.time > start }.map(\.event)
            #expect(
                ConnectionStreamAudit.violations(in: events, capabilities: .demo, finished: true).isEmpty,
                "from \(start)"
            )
        }
    }

    @Test func `a stream that starts late reports each open connection with its first sighting`() async throws {
        let clock = DemoClock(start: Day.at(9, 31, 20))
        let stream = DemoConnectionProvider(scenario: Day.scenario, clock: clock).events()
        clock.finish()
        let opening = await collect(stream).compactMap(\.record)
        #expect(opening.contains { $0.firstSeen < Day.at(9, 31, 20) })
        for record in opening {
            let final = try #require(Day.scenario.connections.first { $0.id == record.id })
            #expect(record.firstSeen == final.firstSeen)
            #expect(record.firstSeen <= Day.at(9, 31, 20))
            #expect(record.lastSeen == Day.at(9, 31, 20))
        }
    }

    @Test func `the whole day fits in one subscriber's buffer, so demo mode never falls behind`() async {
        #expect(await Self.wholeDay().count <= ProviderStream.bufferLimit)
    }

    @Test func `every record agrees with the demo capabilities`() async {
        let clock = DemoClock(start: Day.now)
        let opening = DemoConnectionProvider(scenario: Day.scenario, clock: clock).events()
        clock.finish()
        let records = await (Self.wholeDay() + collect(opening)).compactMap(\.record)
            + Day.scenario.connections

        #expect(records.count > 600)
        for record in records {
            #expect(ProviderCapabilities.demo.contradictions(in: record).isEmpty)
            #expect(record.source == .demo)
        }
        for event in await Self.wholeDay() {
            if case let .ended(connection) = event {
                #expect(connection.end?.isExact == true)
            }
        }
    }

    @Test func `each call returns a new stream with the same events`() async {
        let clock = DemoClock(start: Day.scenario.dayStart)
        let provider = DemoConnectionProvider(scenario: Day.scenario, clock: clock)
        let first = provider.events()
        let second = provider.events()
        clock.advance(to: Day.now)
        clock.finish()
        let firstEvents = await collect(first)
        #expect(await collect(second) == firstEvents)
        #expect(!firstEvents.isEmpty)
    }

    @Test func `the same now gives the same day`() async {
        let again = DemoScenario(now: Day.now)
        #expect(again == Day.scenario)
        #expect(await Self.wholeDay(again) == Self.wholeDay())
    }

    @Test func `a later now moves every time by the same amount`() async {
        let shift: TimeInterval = 86400 * 7 + 1234
        let later = await Self.wholeDay(DemoScenario(now: Day.now.addingTimeInterval(shift)))
        let earlier = await Self.wholeDay()
        #expect(later.count == earlier.count)
        for (moved, original) in zip(later, earlier) where moved != .resynchronized {
            #expect(moved.time.timeIntervalSince(original.time) == shift)
        }
    }
}
