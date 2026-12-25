// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// Each subscriber's bounded buffer: what a slow subscriber loses, and how it is told.
struct SubscriberBufferTests {
    static let tool = Fixture.key(40, started: 3)

    /// The tool holding connected sockets with these handles, each to a remote whose last byte is its handle.
    static func holding(_ handles: [UInt64]) -> [ProcessKey: SocketsReading] {
        [tool: .complete(handles
                .map { Fixture.connected($0, local: UInt16(50000 + $0), to: Fixture.remote(UInt8($0))) })]
    }

    static let processes = [Fixture.facts(tool)]

    /// Ten open at most, so a buffer of thirteen; a subscriber that took the first look's three, then nothing. Each
    /// look ends with the event that says it completed.
    static func behind() -> (CoreDriver, ConnectionSubscriber) {
        var driver = CoreDriver(limit: 10)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        driver.look(at: 0, processes, sockets: holding([1, 2, 3]))
        #expect(subscriber.take(from: &driver).map(\.summary)
            == ["resynchronized", "appeared 1", "appeared 2", "appeared 3", "looked"])
        driver.look(at: 5, processes, sockets: holding([2, 3, 4]))
        driver.look(at: 10, processes, sockets: holding([3, 4]))
        driver.look(at: 15, processes, sockets: holding([3, 4, 5, 6]))
        driver.look(at: 20, processes, sockets: holding([3, 5, 6]))
        driver.look(at: 25, processes, sockets: holding([3, 5, 6, 7, 8]))
        return (driver, subscriber)
    }

    @Test func `a subscriber that keeps up is given its opening and then every look's events, in order`() {
        var driver = CoreDriver(limit: 6)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        driver.look(at: 0, Self.processes, sockets: Self.holding([1, 2]))
        #expect(subscriber.take(from: &driver).map(\.summary) == [
            "resynchronized", "appeared 1", "appeared 2", "looked",
        ])
        driver.look(at: 5, Self.processes, sockets: Self.holding([2, 3]))
        #expect(subscriber.take(from: &driver).map(\.summary) == ["ended 1", "appeared 3", "looked"])
        #expect(subscriber.latestLook == Fixture.at(5))
        #expect(driver.core.nextConnectionEvent(for: 1) == nil)
        #expect(subscriber.audit.violations.isEmpty)
        #expect(driver.core.timesFellBehind(1) == 0)
    }

    /// A connection opens and the one before it ends at every look, for `looks` looks: two events a look. After each
    /// look the subscriber takes all but `leaving` of what waits. Returns the most events its buffer ever stored, and
    /// how many it stores at the end.
    static func churn(looks: Int, leaving: Int) -> Storage {
        var driver = CoreDriver(limit: 6)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        var most = 0
        for look in 0 ..< looks {
            let handle = UInt64(look % 200 + 1)
            driver.look(at: Double(look) * 5, processes, sockets: holding([handle]))
            subscriber.take(max(0, driver.core.pendingEvents(for: 1) - leaving), from: &driver)
            most = max(most, driver.core.storedEvents(for: 1))
        }
        #expect(driver.core.timesFellBehind(1) == 0)
        #expect(subscriber.audit.violations.isEmpty)
        return Storage(most: most, last: driver.core.storedEvents(for: 1), limit: driver.core.bufferLimit)
    }

    /// What a buffer stored over a run: the most at once, at the end, and its limit.
    struct Storage {
        var most: Int
        var last: Int
        var limit: Int
    }

    @Test func `a subscriber that keeps up holds its buffer flat, and one that has taken everything stores nothing`() {
        let fast = Self.churn(looks: 2000, leaving: 0)
        #expect(fast.most <= 2)
        #expect(fast.last == 0)
        // One that leaves an event each time never falls behind, and its buffer stays within twice its limit.
        let lagging = Self.churn(looks: 2000, leaving: 1)
        #expect(lagging.most <= 2 * lagging.limit)
    }

    @Test func `a full buffer is emptied, never only its oldest, and the subscriber is told what it lost`() {
        var (driver, subscriber) = Self.behind()
        // Thirteen events wait, the most a buffer of thirteen holds.
        #expect(driver.core.pendingEvents(for: 1) == driver.core.bufferLimit)
        #expect(driver.core.timesFellBehind(1) == 0)
        driver.look(at: 30, Self.processes, sockets: Self.holding([3, 6, 7, 8]))
        #expect(driver.core.timesFellBehind(1) == 1)
        let told = subscriber.take(from: &driver)
        // The gap from the last moment it was given to the latest look, every connection open now as it stands, the
        // final records of the two it held that closed, the latest look, and the marker. Nothing of 4 or 5, which
        // opened and closed unseen by it.
        #expect(told.map(\.summary) == [
            "gap subscriberFellBehind", "appeared 3", "appeared 6", "appeared 7", "appeared 8", "ended 1", "ended 2",
            "looked", "resynchronized",
        ])
        guard case let .gap(gap) = told.first else { return }
        #expect(gap.from == Fixture.at(0))
        #expect(gap.to == Fixture.at(30))
        #expect(subscriber.audit.violations.isEmpty)
        #expect(subscriber.audit.finish() == nil)
        // Having taken everything, it holds what the provider holds open.
        #expect(subscriber.held == Set(driver.core.state.openConnections.map(\.id)))
    }

    @Test func `final records that do not fit the resync are left out, and end inside the gap`() {
        var driver = CoreDriver(limit: 4)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        driver.look(at: 0, Self.processes, sockets: Self.holding([1, 2, 3, 4]))
        subscriber.take(from: &driver)
        driver.look(at: 5, Self.processes, sockets: Self.holding([5, 6, 7, 8]))
        driver.look(at: 10, Self.processes, sockets: Self.holding([5, 6, 7, 9]))
        let told = subscriber.take(from: &driver)
        // Four open and the latest look fill the resync: no room for the four that ended.
        #expect(told.map(\.summary) == [
            "gap subscriberFellBehind", "appeared 5", "appeared 6", "appeared 7", "appeared 9", "looked",
            "resynchronized",
        ])
        #expect(told.count == driver.core.bufferLimit)
        #expect(subscriber.audit.violations.isEmpty)
        #expect(subscriber.held == Set(driver.core.state.openConnections.map(\.id)))
    }

    @Test func `falling behind again during a resync voids it: a new gap from the end of the one before`() {
        var (driver, subscriber) = Self.behind()
        driver.look(at: 30, Self.processes, sockets: Self.holding([3, 6, 7, 8]))
        // It takes the gap and one record of the resync, then stops.
        #expect(subscriber.take(2, from: &driver).map(\.summary) == ["gap subscriberFellBehind", "appeared 3"])
        driver.look(at: 35, Self.processes, sockets: Self.holding([3, 10, 11, 12, 13]))
        #expect(driver.core.timesFellBehind(1) == 2)
        let told = subscriber.take(from: &driver)
        guard case let .gap(gap) = told.first else {
            Issue.record("The new resync did not start with a gap")
            return
        }
        #expect(gap.from == Fixture.at(30))
        #expect(gap.to == Fixture.at(35))
        #expect(told.last == .resynchronized)
        // The held records that closed in either lost span are ended; 7 was never held, so its end is not sent.
        #expect(Set(told.map(\.summary)).isSuperset(of: ["ended 1", "ended 2"]))
        #expect(!told.map(\.summary).contains("ended 7"))
        #expect(subscriber.audit.violations.isEmpty)
        #expect(subscriber.audit.finish() == nil)
        #expect(subscriber.held == Set(driver.core.state.openConnections.map(\.id)))
    }

    @Test func `a subscriber that took nothing falls behind from the stream's start`() {
        var driver = CoreDriver(limit: 2)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        driver.look(at: 0, Self.processes, sockets: Self.holding([1, 2]))
        driver.look(at: 5, Self.processes, sockets: Self.holding([3, 4]))
        let told = subscriber.take(from: &driver)
        guard case let .gap(gap) = told.first else {
            Issue.record("No gap")
            return
        }
        // Its opening was the marker alone, before any look: the stream started at the stream's base. The two new
        // connections wait over the limit, so nothing is open, and it held nothing that ended. The latest look is
        // restated.
        #expect(gap.from == Fixture.start)
        #expect(told.map(\.summary) == ["gap subscriberFellBehind", "looked", "resynchronized"])
        driver.look(at: 10, Self.processes, sockets: Self.holding([3, 4]))
        #expect(subscriber.take(from: &driver).map(\.summary) == ["appeared 3", "appeared 4", "looked"])
        #expect(subscriber.audit.violations.isEmpty)
    }

    @Test func `a subscriber that joins later starts from the latest look, and others are not held back by it`() {
        var driver = CoreDriver(limit: 6)
        var early = ConnectionSubscriber(1, in: &driver)
        driver.look(at: 0, Self.processes, sockets: Self.holding([1, 2]))
        var late = ConnectionSubscriber(2, in: &driver)
        #expect(late.take(from: &driver).map(\.summary) == ["appeared 1", "appeared 2", "looked", "resynchronized"])
        driver.look(at: 5, Self.processes, sockets: Self.holding([2]))
        #expect(late.take(from: &driver).map(\.summary) == ["ended 1", "looked"])
        #expect(early.take(from: &driver).map(\.summary)
            == ["resynchronized", "appeared 1", "appeared 2", "looked", "ended 1", "looked"])
        driver.core.unsubscribe(1)
        #expect(driver.core.nextConnectionEvent(for: 1) == nil)
        #expect(!driver.core.isSubscribed(1))
        #expect(late.audit.violations.isEmpty && early.audit.violations.isEmpty)
    }

    @Test func `a process resync is in ancestor order: a parent's exit before its new child's report`() {
        var driver = CoreDriver(limit: 3)
        var subscriber = ProcessSubscriber(1, in: &driver)
        let shell = Fixture.key(10)
        let tool = Fixture.key(11, started: 2)
        let child = Fixture.key(12, started: 3)
        driver.look(at: 0, [Fixture.facts(shell)])
        subscriber.take(from: &driver)
        // The shell starts a tool, the tool a child; then both exit, the child naming the tool as its parent as first
        // reported, and the child runs two programs in turn. The shell was all that ran at first, so with its exit the
        // first pass over the signatures is over. The subscriber reads none of it until the end.
        driver.look(at: 5, [Fixture.facts(shell), Fixture.facts(tool, parent: shell)])
        driver.look(
            at: 10,
            [Fixture.facts(shell), Fixture.facts(tool, parent: shell), Fixture.facts(child, parent: tool)]
        )
        driver.look(at: 15, [Fixture.facts(child, parent: tool)])
        driver.look(at: 20, [Fixture.facts(child, parent: tool, program: "example-other")])
        // A buffer of six: the look of 25 s does not fit.
        #expect(driver.core.timesFellBehind(1) == 0)
        driver.look(at: 25, [Fixture.facts(child, parent: tool, program: "example-third")])
        #expect(driver.core.timesFellBehind(1) == 1)
        let told = subscriber.take(from: &driver)
        #expect(told.first.map(\.summary) == "gap subscriberFellBehind")
        #expect(told.suffix(2) == [.resynchronized, .firstPassEnded(Fixture.at(25))])
        // The shell, which it held, exited; the child is reported; the tool, never given to it, is not mentioned.
        #expect(told.map(\.summary).contains("exited 10"))
        #expect(told.map(\.summary).contains("appeared 12"))
        #expect(!told.map(\.summary).contains("exited 11"))
        #expect(subscriber.audit.violations.isEmpty)
        #expect(subscriber.audit.finish() == nil)
    }

    /// A review's schedule: a chain 6, 7, 14; the subscriber takes 7's exit at 55 s and stops; 14 exits at 70 s and 6
    /// at 120 s; it asks at 135 s, after the table would have let 7 go. Another process runs a new program at each
    /// look, so the stream's time moves and the buffer fills. With a table that keeps an exit no time at all, the
    /// look that reports 14's exit would let 7 go at once.
    @Test(arguments: [ProcessTableState(), ProcessTableState(keptAfterExit: .zero)])
    func `a process resync keeps ancestor order when a process between two it reports has left the table`(
        table: ProcessTableState
    ) {
        var driver = CoreDriver(limit: 4, table: table)
        var subscriber = ProcessSubscriber(1, in: &driver)
        let top = Fixture.key(6)
        let middle = Fixture.key(7, started: 2)
        let bottom = Fixture.key(14, started: 3)
        let busy = Fixture.key(20, started: 4)
        func look(at seconds: Int) {
            var facts = [Fixture.facts(busy, program: "example-\(seconds)")]
            if seconds < 120 {
                facts.append(Fixture.facts(top))
            }
            if seconds < 55 {
                facts.append(Fixture.facts(middle, parent: top))
            }
            if seconds < 70 {
                facts.append(Fixture.facts(bottom, parent: middle))
            }
            driver.look(at: Double(seconds), facts)
        }
        for seconds in stride(from: 0, through: 55, by: 5) {
            look(at: seconds)
            subscriber.take(from: &driver)
        }
        #expect(subscriber.held == [top, bottom, busy])
        for seconds in stride(from: 60, through: 135, by: 5) {
            look(at: seconds)
        }
        #expect(driver.core.timesFellBehind(1) == 1)
        let told = subscriber.take(from: &driver).map(\.summary)
        #expect(told.first == "gap subscriberFellBehind")
        let parentExit = told.firstIndex(of: "exited 6")
        let childExit = told.firstIndex(of: "exited 14")
        #expect(parentExit != nil && childExit != nil)
        #expect((parentExit ?? .max) < (childExit ?? .min), "\(told)")
        #expect(subscriber.audit.violations.isEmpty, "\(subscriber.audit.violations)")
        #expect(subscriber.audit.finish() == nil)
    }
}
