// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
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

        await provider.setAttention(Attention(isWatched: true, focus: []))
        #expect(await provider.capabilities() == .demo)
    }

    @Test func `a stream starts with every connection open when it starts`() async {
        let clock = DemoClock(start: Day.now)
        let stream = DemoConnectionProvider(scenario: Day.scenario, clock: clock).events()
        clock.finish()
        let events = await collect(stream)

        let open = Day.scenario.connections.filter { $0.end == nil }
        #expect(!open.isEmpty)
        #expect(events == open.map { .appeared($0) })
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
        #expect(collector.events.count <= openAtStart.count)

        clock.advance(to: Day.at(9, 13))
        clock.finish()
        let events = await collector.finished()

        let opening = events.prefix(openAtStart.count)
        #expect(opening.compactMap(\.record).map(\.id) == openAtStart.map(\.id))
        #expect(opening.allSatisfy { $0.isAppeared })
        let later = events.dropFirst(openAtStart.count)
        #expect(!later.isEmpty)
        #expect(later.allSatisfy { $0.time > start && $0.time <= Day.at(9, 13) })
    }

    @Test func `the stream reports changes in time order`() async {
        let events = await Self.wholeDay()
        let times = events.map(\.time)
        #expect(times == times.sorted())
        #expect(events.count > Day.scenario.connections.count * 2)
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
            case let .ended(id, end):
                var connection = try #require(state[id])
                connection.end = end
                state[id] = connection
            case .gap:
                Issue.record("The sample day has no gaps")
            }
        }
        for expected in Day.scenario.connections {
            let replayed = try #require(state[expected.id])
            #expect(replayed.bytes == expected.bytes)
            #expect(replayed.end == expected.end)
            #expect(replayed.firstSeen == expected.firstSeen)
        }
        #expect(state.count == Day.scenario.connections.count)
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
            if case let .ended(_, end) = event {
                #expect(end.isExact)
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
        for (moved, original) in zip(later, earlier) {
            #expect(moved.time.timeIntervalSince(original.time) == shift)
        }
    }
}
