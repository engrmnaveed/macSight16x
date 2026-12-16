// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The event that tells each reader a look completed (M2-00's seventh part, its fix round): after every completed look,
/// capped or not, and never after a failed look or a round; restated by an opening and a resync as their last event
/// before the marker; and a resync with the open-record limit full still fits one buffer.
struct SamplingLookedTests {
    static let tool = Fixture.key(40, started: 3)
    static let helper = Fixture.key(41, started: 4)
    static let shared = Fixture.connected(7)

    static func connectionSummaries(_ subscriber: inout ConnectionSubscriber, _ driver: inout CoreDriver) -> [String] {
        subscriber.take(from: &driver).map(\.summary)
    }

    @Test func `each completed look ends with the event that says so, capped or not, and a failed look sends none`() {
        var driver = CoreDriver()
        var subscriber = ConnectionSubscriber(1, in: &driver)
        #expect(Self.connectionSummaries(&subscriber, &driver) == ["resynchronized"])
        let tool = Fixture.facts(Self.tool)
        driver.look(at: 0, [tool], sockets: [Self.tool: .complete([Self.shared])])
        #expect(Self.connectionSummaries(&subscriber, &driver) == ["appeared 10", "looked"])
        // A quiet look still says it looked.
        driver.look(at: 5, [tool], sockets: [Self.tool: .complete([Self.shared])])
        #expect(Self.connectionSummaries(&subscriber, &driver) == ["looked"])
        // A look that stopped at the sockets' cap: the connection is no longer sighted, and the look completed.
        driver.look(at: 10, [tool], sockets: [Self.tool: .stoppedAtCap([])])
        #expect(Self.connectionSummaries(&subscriber, &driver) == ["updated 10", "looked"])
        driver.failedLook(at: 15)
        #expect(Self.connectionSummaries(&subscriber, &driver).isEmpty)
        driver.look(at: 20, [tool], sockets: [Self.tool: .complete([Self.shared])])
        #expect(Self.connectionSummaries(&subscriber, &driver) == ["gap sourceFailed", "updated 10", "looked"])
        #expect(subscriber.latestLook == Fixture.at(20))
        #expect(subscriber.taken.last == .lookedAt(Fixture.at(20)))
        #expect(subscriber.audit.violations.isEmpty)
    }

    @Test func `a round of the fork watch sends no look`() {
        let shell = SamplingCoreForkWatchTests.shell
        let child = SamplingCoreForkWatchTests.child
        let watch = ScriptedForkWatch(alive: [shell, child])
        var driver = SamplingCoreForkWatchTests.watchingShell(watch)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        subscriber.take(from: &driver)
        let world = ScriptedProcesses(list: Fixture.list([Fixture.facts(shell), Fixture.facts(child, parent: shell)]))
        let round = driver.round(
            at: 0.3,
            processes: world,
            sockets: LimitedSockets([child: [Self.shared]]),
            watch: watch,
            notices: [.forked(shell)]
        )
        #expect(round?.outcome.connectionEvents.map(\.summary) == ["appeared 10"])
        #expect(Self.connectionSummaries(&subscriber, &driver) == ["appeared 10"])
        #expect(subscriber.latestLook == Fixture.at(0))
        #expect(driver.core.connectionCapabilities.latestLook == .known(Fixture.at(0)))
        #expect(subscriber.audit.violations.isEmpty)
    }

    @Test func `an opening restates the latest look as its last event before the marker, and none before the first`() {
        var driver = CoreDriver()
        #expect(driver.core.state.connectionOpening() == [.resynchronized])
        driver.look(at: 0, [Fixture.facts(Self.tool)], sockets: [Self.tool: .complete([Self.shared])])
        driver.look(at: 5, [Fixture.facts(Self.tool)], sockets: [Self.tool: .stoppedAtCap([])])
        var subscriber = ConnectionSubscriber(1, in: &driver)
        let opening = subscriber.take(from: &driver)
        #expect(opening.map(\.summary) == ["appeared 10", "looked", "resynchronized"])
        #expect(opening.dropLast().last == .lookedAt(Fixture.at(5)))
        #expect(subscriber.latestLook == Fixture.at(5))
        #expect(subscriber.audit.violations.isEmpty)
    }

    @Test func `a resync restates the latest look last, and fits one buffer with the open-record limit full`() {
        var driver = CoreDriver(limit: 3)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        let three = [Self.shared, Fixture.connected(8, local: 50001), Fixture.connected(9, local: 50002)]
        driver.look(at: 0, [Fixture.facts(Self.tool)], sockets: [Self.tool: .complete(three)])
        driver.look(at: 5, [Fixture.facts(Self.tool)], sockets: [Self.tool: .failed(.refused)])
        #expect(driver.core.timesFellBehind(1) == 1)
        #expect(driver.core.pendingEvents(for: 1) <= driver.core.bufferLimit)
        let taken = subscriber.take(from: &driver)
        // The gap, three records restated, the latest look, the marker: within the buffer's limit.
        #expect(taken.map(\.summary) == [
            "gap subscriberFellBehind", "appeared 10", "appeared 10", "appeared 10", "looked", "resynchronized",
        ])
        #expect(taken.count <= driver.core.bufferLimit)
        #expect(taken.dropLast().last == .lookedAt(Fixture.at(5)))
        #expect(subscriber.audit.violations.isEmpty)
        // A real stream's buffer stays within the contract's limit, one place kept for that look.
        #expect(CoreDriver().core.bufferLimit == ProviderStream.bufferLimit)
        #expect(Fixture.configuration().openRecordLimit == ProviderStream.openRecordLimit - 1)
    }
}
