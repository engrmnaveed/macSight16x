// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

struct DemoProcessUsageProviderTests {
    static let snapshot = SampleUsage.snapshot(for: Day.scenario)

    /// A provider on a clock of its own, standing at `time`.
    static func provider(at time: Date) -> (DemoProcessUsageProvider, DemoClock) {
        let clock = DemoClock(start: time)
        return (DemoProcessUsageProvider(scenario: Day.scenario, clock: clock), clock)
    }

    @Test func `there is no snapshot before the first pass, and the sample's once the clock reaches now`() async {
        let (provider, clock) = Self.provider(at: Day.scenario.dayStart)
        #expect(await provider.latest() == nil)
        clock.advance(to: Day.now.addingTimeInterval(-1))
        #expect(await provider.latest() == nil)
        clock.advance(to: Day.now)
        #expect(await provider.latest() == Self.snapshot)
        // Past "now" nothing changes: the sample day has nothing after it.
        clock.advance(to: Day.now.addingTimeInterval(3600))
        #expect(await provider.latest() == Self.snapshot)
    }

    @Test func `a stream that starts after the first pass begins with it, and stays open`() async {
        let (provider, clock) = Self.provider(at: Day.now)
        let collector = await Collector(provider.updates())
        clock.advance(to: Day.now.addingTimeInterval(60))
        clock.finish()
        #expect(await collector.finished() == [Self.snapshot])
    }

    @Test func `a stream that starts before it waits for the clock to reach it, and gives it once`() async {
        let (provider, clock) = Self.provider(at: Day.scenario.dayStart)
        let collector = await Collector(provider.updates())
        clock.advance(to: Day.now.addingTimeInterval(-60))
        #expect(collector.events.isEmpty)
        clock.advance(to: Day.now)
        clock.advance(to: Day.now.addingTimeInterval(600))
        clock.finish()
        #expect(await collector.finished() == [Self.snapshot])
    }

    @Test func `a demo that ends before the first pass ends the stream with nothing`() async {
        let (provider, clock) = Self.provider(at: Day.scenario.dayStart)
        let collector = await Collector(provider.updates())
        clock.finish()
        #expect(await collector.finished().isEmpty)
    }

    @Test func `each stream has the snapshot of its own, and one that stops does not stop another`() async {
        let (provider, clock) = Self.provider(at: Day.scenario.dayStart)
        let first = await provider.updates()
        let second = await Collector(provider.updates())
        // The first subscriber reads nothing and is dropped.
        _ = first
        clock.advance(to: Day.now)
        clock.finish()
        #expect(await second.finished() == [Self.snapshot])
    }

    @Test func `being watched changes nothing`() async {
        let (provider, _) = Self.provider(at: Day.now)
        await provider.setWatched(true)
        #expect(await provider.latest() == Self.snapshot)
        await provider.setWatched(false)
        #expect(await provider.latest() == Self.snapshot)
    }

    @Test func `a session serves it on the session's clock`() async {
        let session = DemoSession(scenario: Day.scenario)
        #expect(await session.processUsage.latest() == nil)
        session.start()
        let snapshot = await session.processUsage.latest()
        #expect(snapshot == Self.snapshot)
        // The figures belong to the processes of the sample day the session plays.
        let keys = Set(session.scenario.processes.map(\.key))
        #expect(snapshot?.processes.filter { keys.contains($0.key) }.count == 10)
    }
}
