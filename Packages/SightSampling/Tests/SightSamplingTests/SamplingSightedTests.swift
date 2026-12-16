// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// Whether a reported connection is still sighted (M2-00's seventh part): true when first reported; false at the look
/// that could not tell, every process known to hold its socket being one the look did not read whole; true again at
/// the look or round that sees it; restated as it stands in an opening and a resync. A change is sent as `updated`; a
/// sighting alone sends nothing.
struct SamplingSightedTests {
    static let agent = Fixture.key(200, started: 20)
    static let helper = Fixture.key(201, started: 21)
    static let shared = Fixture.connected(7)

    static let processes = [Fixture.facts(agent), Fixture.facts(helper, parent: agent)]

    static func look(_ sockets: [ProcessKey: SocketsReading], processes: [ProcessFacts] = processes) -> LookFindings {
        Fixture.findings(processes, sockets: sockets)
    }

    /// One look after a first look at 0 s that saw the socket held by the agent, or by both processes: what the look
    /// at 5 s sends, and the record it leaves.
    struct Transition: CustomTestStringConvertible, Sendable {
        let name: String
        let bothHold: Bool
        let sockets: [ProcessKey: SocketsReading]
        let sent: [String]
        let sighted: Bool
        let lastSeen: TimeInterval
        let underHelper: Bool

        var testDescription: String {
            name
        }
    }

    static let transitions = [
        Transition(
            name: "still held by the holder that reports it", bothHold: false,
            sockets: [agent: .complete([shared])], sent: [], sighted: true, lastSeen: 5, underHelper: false
        ),
        Transition(
            name: "its holder's sockets refused", bothHold: false,
            sockets: [agent: .failed(.refused)], sent: ["updated 10"], sighted: false, lastSeen: 0, underHelper: false
        ),
        Transition(
            name: "its holder's sockets not supported", bothHold: false,
            sockets: [agent: .failed(.notSupported)], sent: ["updated 10"], sighted: false, lastSeen: 0,
            underHelper: false
        ),
        Transition(
            name: "its holder cut at a cap", bothHold: false,
            sockets: [agent: .stoppedAtCap([])], sent: ["updated 10"], sighted: false, lastSeen: 0, underHelper: false
        ),
        Transition(
            name: "its holder not reached", bothHold: false,
            sockets: [agent: .notRead], sent: ["updated 10"], sighted: false, lastSeen: 0, underHelper: false
        ),
        Transition(
            name: "handed over to a holder read whole", bothHold: true,
            sockets: [agent: .complete([]), helper: .complete([shared])], sent: [], sighted: true, lastSeen: 5,
            underHelper: true
        ),
        Transition(
            name: "handed over to a holder that is not read", bothHold: true,
            sockets: [agent: .complete([]), helper: .failed(.refused)], sent: ["updated 10"], sighted: false,
            lastSeen: 0, underHelper: true
        ),
        Transition(
            name: "its holder not read, another read whole holding it", bothHold: true,
            sockets: [agent: .failed(.refused), helper: .complete([shared])], sent: [], sighted: true, lastSeen: 5,
            underHelper: false
        ),
        Transition(
            name: "both holders not read", bothHold: true,
            sockets: [agent: .failed(.refused), helper: .stoppedAtCap([])], sent: ["updated 10"], sighted: false,
            lastSeen: 0, underHelper: false
        ),
    ]

    @Test func `a connection first reported is sighted`() {
        var run = Run()
        let outcome = run.look(0, Self.look([Self.agent: .complete([Self.shared])]))
        guard case let .appeared(connection)? = outcome.connectionEvents.first else {
            Issue.record("The connection was not reported")
            return
        }
        #expect(connection.sighted == true)
        #expect(run.violations.isEmpty)
    }

    @Test(arguments: transitions)
    func `one look after the connection was seen`(_ transition: Transition) {
        var run = Run()
        let first: [ProcessKey: SocketsReading] = transition.bothHold
            ? [Self.agent: .complete([Self.shared]), Self.helper: .complete([Self.shared])]
            : [Self.agent: .complete([Self.shared])]
        run.look(0, Self.look(first))
        let outcome = run.look(5, Self.look(transition.sockets))
        #expect(outcome.connectionEvents.filter { $0.reportedGap == nil }.map(\.summary) == transition.sent)
        let record = run.state.openConnections.first
        #expect(record?.sighted == transition.sighted)
        #expect(record?.lastSeen == Fixture.at(transition.lastSeen))
        // The record keeps the process that opened it, whichever holder it now stands under.
        #expect(record?.process == .known(Self.agent))
        if case let .updated(update)? = outcome.connectionEvents.last {
            #expect(update == record)
        }
        let holder = transition.underHelper ? Self.helper : Self.agent
        #expect(run.state.openConnectionKeys == [holder])
        #expect(run.violations.isEmpty)
    }

    @Test func `seen again, it is sighted again, last seen at that look, and that is sent`() {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Self.shared])]))
        run.look(5, Self.look([Self.agent: .failed(.refused)]))
        // Still not read: nothing changed, nothing is sent.
        #expect(run.look(10, Self.look([Self.agent: .failed(.refused)])).connectionEvents.isEmpty)
        let again = run.look(15, Self.look([Self.agent: .complete([Self.shared])]))
        #expect(again.connectionEvents.map(\.summary) == ["updated 10"])
        guard case let .updated(record)? = again.connectionEvents.first else { return }
        #expect(record.sighted == true)
        #expect(record.lastSeen == Fixture.at(15))
        #expect(record.firstSeen == Fixture.at(0))
        #expect(run.violations.isEmpty)
    }

    @Test func `an update that says a connection is no longer sighted carries its last sighting, the buffer's floor`(
    ) throws {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Self.shared])]))
        let lost = try #require(run.look(5, Self.look([Self.agent: .failed(.refused)])).connectionEvents.first)
        #expect(lost.summary == "updated 10")
        // Not the look's moment: the last real sighting, which a buffer takes as a floor, unchecked.
        #expect(lost.reportedMoment == Fixture.at(0))
        let again = try #require(run.look(10, Self.look([Self.agent: .complete([Self.shared])])).connectionEvents.first)
        #expect(again.reportedMoment == Fixture.at(10))
    }

    @Test func `a connection that ends while not sighted carries its true last sighting`() {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Self.shared])]))
        run.look(5, Self.look([Self.agent: .failed(.refused)]))
        let ended = run.look(10, Self.look([Self.agent: .complete([])]))
        #expect(ended.connectionEvents.map(\.summary) == ["ended 10"])
        guard case let .ended(final)? = ended.connectionEvents.first else { return }
        #expect(final.lastSeen == Fixture.at(0))
        #expect(final.end == ConnectionEnd(time: Fixture.at(10), isExact: false))
        #expect(final.sighted == false)
        // Found gone the same way.
        var gone = Run()
        gone.look(0, Self.look([Self.agent: .complete([Self.shared])]))
        gone.look(5, Self.look([Self.agent: .failed(.refused)]))
        let exited = gone.look(10, Self.look([:], processes: [Self.processes[1]]))
        #expect(exited.connectionEvents.map(\.summary) == ["ended 10"])
        #expect(run.violations.isEmpty && gone.violations.isEmpty)
    }

    @Test func `a round may make a connection sighted again, and never makes it not sighted`() {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Self.shared]), Self.helper: .complete([Self.shared])]))
        // The reporting holder, read whole by a round without the socket: the other holder, not read by the round,
        // keeps it, and the round cannot tell, so it stays sighted.
        let lets = run.round(1, Self.round([Self.agent: .complete([])]))
        #expect(lets.connectionEvents.isEmpty)
        #expect(run.state.openConnections.first?.sighted == true)
        #expect(run.state.openConnectionKeys == [Self.helper])
        // A look that does not read that holder says the connection is no longer sighted.
        let look = run.look(5, Self.look([Self.agent: .complete([]), Self.helper: .failed(.refused)]))
        #expect(look.connectionEvents.map(\.summary) == ["updated 10"])
        // A round whose read of that holder is refused changes nothing.
        #expect(run.round(6, Self.round([Self.helper: .failed(.refused)])).connectionEvents.isEmpty)
        // A round that reads it whole with the socket sees the connection: sighted again, at the round's moment.
        let seen = run.round(7, Self.round([Self.helper: .complete([Self.shared])]))
        #expect(seen.connectionEvents.map(\.summary) == ["updated 10"])
        guard case let .updated(record)? = seen.connectionEvents.first else { return }
        #expect(record.sighted == true)
        #expect(record.lastSeen == Fixture.at(7))
        #expect(run.violations.isEmpty)
    }

    @Test func `an opening restates each connection with its sighting and last sighting as they stand`() {
        var driver = CoreDriver()
        driver.look(at: 0, Self.processes, sockets: [Self.agent: .complete([Self.shared, Fixture.connected(8)])])
        driver.look(at: 5, Self.processes, sockets: [Self.agent: .stoppedAtCap([Self.shared])])
        var subscriber = ConnectionSubscriber(1, in: &driver)
        let opening = subscriber.take(from: &driver)
        let records = opening.compactMap { event -> ObservedConnection? in
            if case let .appeared(record) = event {
                return record
            }
            return nil
        }
        #expect(records.map(\.sighted) == [false, false])
        #expect(records.map(\.lastSeen) == [Fixture.at(0), Fixture.at(0)])
        #expect(opening.last == .resynchronized)
        // Read whole again: each is sighted again, and the subscriber is told.
        driver.look(at: 10, Self.processes, sockets: [Self.agent: .complete([Self.shared, Fixture.connected(8)])])
        let after = subscriber.take(from: &driver)
        #expect(after.map(\.summary) == ["gap fellBehind", "updated 10", "updated 10", "looked"])
        #expect(subscriber.audit.violations.isEmpty)
    }

    @Test func `a resync restates each connection with its sighting as it stands, and drops what changed meanwhile`() {
        var driver = CoreDriver(limit: 3)
        var subscriber = ConnectionSubscriber(1, in: &driver)
        let three = [Self.shared, Fixture.connected(8, local: 50001), Fixture.connected(9, local: 50002)]
        driver.look(at: 0, Self.processes, sockets: [Self.agent: .complete(three)])
        // Three updates do not fit after the opening and three reports: the subscriber falls behind.
        driver.look(at: 5, Self.processes, sockets: [Self.agent: .failed(.refused)])
        #expect(driver.core.timesFellBehind(1) == 1)
        let taken = subscriber.take(from: &driver)
        #expect(taken.first?.isFallBehindGap == true)
        let restated = taken.compactMap { event -> ObservedConnection? in
            if case let .appeared(record) = event {
                return record
            }
            return nil
        }
        #expect(restated.count == 3)
        #expect(restated.allSatisfy { $0.sighted == false && $0.lastSeen == Fixture.at(0) })
        #expect(taken.last == .resynchronized)
        #expect(subscriber.audit.violations.isEmpty)
    }

    /// A round's findings: the processes it read again, with their sockets.
    static func round(_ sockets: [ProcessKey: SocketsReading]) -> RoundFindings {
        var found = RoundFindings(sockets: sockets)
        for key in sockets.keys {
            let facts = key == agent ? processes[0] : processes[1]
            found.rereads[key] = ProcessReading(pid: key.pid, facts: .success(facts))
        }
        return found
    }
}

extension SamplingState {
    /// The process each open connection stands under now, in the order they were reported.
    var openConnectionKeys: [ProcessKey] {
        open.sorted { $0.value.sequence < $1.value.sequence }.map(\.key.process)
    }
}
