// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
import Testing

/// The connection side of the pass: sightings, direction at first sight, inexact ends, and nothing claimed that a
/// look did not see.
struct SamplingConnectionTests {
    static let agent = Fixture.key(200, started: 20)
    static let helper = Fixture.key(201, started: 21)

    static func processes(owner: UInt32 = Fixture.person) -> [ProcessFacts] {
        [Fixture.facts(agent, owner: owner), Fixture.facts(helper, parent: agent, owner: owner)]
    }

    static func look(_ sockets: [ProcessKey: SocketsReading], processes: [ProcessFacts] = processes()) -> LookFindings {
        Fixture.findings(processes, sockets: sockets)
    }

    @Test func `a connection seen for the first time is reported as a sighting, with what sampling cannot know`() {
        var run = Run()
        let outcome = run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
        #expect(outcome.connectionEvents.map(\.summary) == ["appeared 10"])
        guard case let .appeared(connection) = outcome.connectionEvents.first else { return }
        #expect(connection.process == .known(Self.agent))
        #expect(connection.direction == .known(.outbound))
        #expect(connection.firstSeen == Fixture.at(0))
        #expect(connection.lastSeen == Fixture.at(0))
        #expect(!connection.firstSeenIsStart)
        #expect(connection.hostName == .unknown(.notCovered))
        #expect(connection.bytes == .unknown(.notCovered))
        #expect(connection.source == .sampling)
        #expect(run.violations.isEmpty)
    }

    @Test func `a connection still there is not reported again, and one gone ends at the look that finds it gone`() {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
        #expect(run.look(5, Self.look([Self.agent: .complete([Fixture.connected(1)])])).connectionEvents.isEmpty)
        let gone = run.look(10, Self.look([Self.agent: .complete([])]))
        #expect(gone.connectionEvents.map(\.summary) == ["ended 10"])
        guard case let .ended(final) = gone.connectionEvents.first else { return }
        #expect(final.lastSeen == Fixture.at(5))
        #expect(final.end == ConnectionEnd(time: Fixture.at(10), isExact: false))
        #expect(run.violations.isEmpty)
    }

    @Test func `a connection accepted on a port the process listens on is inbound, and stays so`() {
        var run = Run()
        let inbound = Fixture.connected(2, local: 8080, to: Fixture.remote(20, port: 61000))
        run.look(0, Self.look([Self.agent: .complete([Fixture.listening(1, port: 8080), inbound])]))
        guard case let .appeared(connection) = run.connectionEvents.first else { return }
        #expect(connection.direction == .known(.inbound))
        // The listener closes; the connection is not reported again, and its direction does not change.
        #expect(run.look(5, Self.look([Self.agent: .complete([inbound])])).connectionEvents.isEmpty)
        #expect(run.state.openConnections.first?.direction == .known(.inbound))
        #expect(run.violations.isEmpty)
    }

    @Test func `a loopback connection is two records, one for each end`() {
        var run = Run()
        let loopback = InternetAddress.ipv4(127, 0, 0, 1)
        let client = SocketReading(
            handle: SocketHandle(1),
            transport: .tcp,
            local: Endpoint(address: loopback, port: 52000),
            state: .connected(remote: Endpoint(address: loopback, port: 8080))
        )
        let server = SocketReading(
            handle: SocketHandle(2),
            transport: .tcp,
            local: Endpoint(address: loopback, port: 8080),
            state: .connected(remote: Endpoint(address: loopback, port: 52000))
        )
        let listener = Fixture.listening(3, port: 8080, on: loopback)
        run.look(0, Self.look([Self.agent: .complete([client, server, listener])]))
        let directions = run.state.openConnections.map(\.direction)
        #expect(Set(directions) == [.known(.outbound), .known(.inbound)])
        #expect(run.violations.isEmpty)
    }

    @Test func `when its process exits, a connection ends at that look`() {
        var run = Run()
        run.look(0, Self.look([Self.helper: .complete([Fixture.connected(1)])]))
        let outcome = run.look(5, Self.look([:], processes: [Self.processes()[0]]))
        #expect(outcome.connectionEvents.map(\.summary) == ["ended 10"])
        #expect(outcome.processEvents.map(\.summary) == ["exited 201"])
        #expect(run.violations.isEmpty)
    }

    @Test func `a process whose sockets were refused is counted, and its connections stay open, ageing`() {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
        let refused = run.look(5, Self.look([Self.agent: .failed(.refused)]))
        // The look could not tell: the connection is no longer sighted, which is sent once.
        #expect(refused.connectionEvents.map(\.summary) == ["updated 10"])
        #expect(refused.counts?.unreadableProcesses == 1)
        #expect(run.state.openConnections.first?.lastSeen == Fixture.at(0))
        #expect(run.state.openConnections.first?.sighted == false)
        let unsupported = run.look(10, Self.look([Self.agent: .failed(.notSupported)]))
        #expect(unsupported.connectionEvents.isEmpty)
        #expect(unsupported.counts?.unreadableProcesses == 1)
        // Read whole again, without the socket: the connection ends there, with its last real sighting.
        let read = run.look(15, Self.look([Self.agent: .complete([])]))
        #expect(read.counts?.unreadableProcesses == 0)
        guard case let .ended(final) = read.connectionEvents.first else {
            Issue.record("The connection was not ended")
            return
        }
        #expect(final.lastSeen == Fixture.at(0))
        #expect(run.violations.isEmpty)
    }

    @Test func `a process that exited before its sockets were read is not counted, and its connections end`() {
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
        let outcome = run.look(5, Self.look([Self.agent: .failed(.gone)]))
        #expect(outcome.counts?.unreadableProcesses == 0)
        #expect(outcome.connectionEvents.map(\.summary) == ["ended 10"])
        #expect(run.violations.isEmpty)
    }

    @Test func `sockets read only to a cap, or not read, end nothing, report nothing, and leave a gap after`() throws {
        for unread in [SocketsReading.stoppedAtCap([Fixture.connected(2, to: Fixture.remote(30))]), .notRead] {
            var run = Run()
            run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
            let capped = run.look(5, Self.look([Self.agent: unread]))
            // Nothing new reported and nothing ended; the connection is no longer sighted.
            #expect(capped.connectionEvents.map(\.summary) == ["updated 10"])
            #expect(capped.counts?.socketsHitCap == true)
            #expect(capped.counts?.unreadableProcesses == 0)
            let next = run.look(10, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
            let gap = try #require(ObservationGap(from: Fixture.at(5), to: Fixture.at(10), reason: .fellBehind))
            #expect(next.connectionEvents.first == .gap(gap))
            #expect(next.connectionEvents.map(\.summary) == ["gap fellBehind", "updated 10"])
            // The process stream lost nothing: its list was whole.
            #expect(next.processEvents.isEmpty)
            #expect(run.violations.isEmpty)
        }
    }

    @Test func `another account's processes are outside the scope: their sockets are not used or counted`() {
        var run = Run()
        let other = Self.processes(owner: Fixture.other)
        let outcome = run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])], processes: other))
        #expect(outcome.connectionEvents.isEmpty)
        #expect(outcome.counts?.unreadableProcesses == 0)
        #expect(outcome.counts?.socketsHitCap == false)
    }

    @Test func `a process whose owner could not be read is counted, and its sockets are not used`() {
        // The review's S5.
        var run = Run()
        var unknownOwner = Fixture.facts(Self.agent)
        unknownOwner.ownerUserID = .unknown(.notReported)
        let outcome = run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])], processes: [unknownOwner]))
        #expect(outcome.connectionEvents.isEmpty)
        #expect(outcome.counts?.unreadableProcesses == 1)
        #expect(outcome.counts?.socketsHitCap == false)
        #expect(run.violations.isEmpty)
    }

    @Test func `a process that leaves the scope while it holds reported connections is counted, and they age`() {
        // The review's S4: a program that runs as another account after an exec keeps its reported connection.
        var run = Run()
        run.look(0, Self.look([Self.agent: .complete([Fixture.connected(1)])]))
        let elsewhere = Self.processes(owner: Fixture.other)
        let left = run.look(5, Self.look([Self.agent: .complete([])], processes: elsewhere))
        #expect(left.connectionEvents.map(\.summary) == ["updated 10"])
        #expect(left.counts?.unreadableProcesses == 1)
        #expect(run.state.openConnections.first?.lastSeen == Fixture.at(0))
        // Once it is gone, the connection ends, not exactly, with its last real sighting.
        let gone = run.look(10, Self.look([:], processes: [elsewhere[1]]))
        #expect(gone.connectionEvents.map(\.summary) == ["ended 10"])
        #expect(gone.counts?.unreadableProcesses == 0)
        #expect(run.violations.isEmpty)
    }

    @Test func `a socket two processes hold is one connection, under the holder that started first`() {
        var run = Run()
        let shared = Fixture.connected(7)
        run.look(0, Self.look([Self.helper: .complete([shared]), Self.agent: .complete([shared])]))
        #expect(run.state.openConnections.map(\.process) == [.known(Self.agent)])
        #expect(run.violations.isEmpty)
    }

    @Test func `when the holder that reports a shared socket lets go, the connection continues under another holder`() {
        // The review's S3: the holder exits, or closes its copy, while another still holds the socket. The connection
        // does not end and begin again; its record keeps the process that opened or accepted it, and its first
        // sighting.
        var run = Run()
        let shared = Fixture.connected(7)
        run.look(0, Self.look([Self.helper: .complete([shared]), Self.agent: .complete([shared])]))
        let exited = run.look(5, Self.look([Self.helper: .complete([shared])], processes: [Self.processes()[1]]))
        #expect(exited.connectionEvents.isEmpty)
        let record = run.state.openConnections.first
        #expect(record?.process == .known(Self.agent))
        #expect(record?.firstSeen == Fixture.at(0))
        #expect(record?.lastSeen == Fixture.at(5))
        // Once the last holder lets go, it ends.
        let closed = run.look(10, Self.look([Self.helper: .complete([])], processes: [Self.processes()[1]]))
        #expect(closed.connectionEvents.map(\.summary) == ["ended 10"])
        #expect(run.violations.isEmpty)

        // A holder that closes its copy, read whole without it, hands it on the same way.
        var again = Run()
        again.look(0, Self.look([Self.helper: .complete([shared]), Self.agent: .complete([shared])]))
        let closedCopy = again.look(5, Self.look([Self.helper: .complete([shared]), Self.agent: .complete([])]))
        #expect(closedCopy.connectionEvents.isEmpty)
        #expect(again.state.openConnections.first?.firstSeen == Fixture.at(0))
        #expect(again.violations.isEmpty)
    }

    @Test func `a connection ends only when a look could tell: not while a holder seen with it is unread`() {
        // The second check's case: the reporting holder closes its copy while the other holder, seen holding the
        // socket the look before, is refused. The connection is kept, its last sighting ageing and no longer sighted,
        // and ends at the look that reads the other holder without it.
        var run = Run()
        let shared = Fixture.connected(7)
        run.look(0, Self.look([Self.agent: .complete([shared]), Self.helper: .complete([shared])]))
        let refused = run.look(5, Self.look([Self.agent: .complete([]), Self.helper: .failed(.refused)]))
        #expect(refused.connectionEvents.map(\.summary) == ["updated 10"])
        #expect(run.state.openConnections.first?.lastSeen == Fixture.at(0))
        // Still unread: still kept, even with the reporting holder gone.
        let stillRefused = run.look(10, Self.look([Self.helper: .failed(.refused)], processes: [Self.processes()[1]]))
        #expect(stillRefused.connectionEvents.isEmpty)
        let read = run.look(15, Self.look([Self.helper: .complete([])], processes: [Self.processes()[1]]))
        #expect(read.connectionEvents.map(\.summary) == ["ended 10"])
        guard case let .ended(record) = read.connectionEvents.first else { return }
        #expect(record.process == .known(Self.agent))
        #expect(record.lastSeen == Fixture.at(0))
        #expect(record.end == ConnectionEnd(time: Fixture.at(15), isExact: false))
        #expect(run.violations.isEmpty)
    }

    @Test func `a holder cut at a cap or not reached keeps a connection the same way`() {
        var run = Run()
        let shared = Fixture.connected(7)
        run.look(0, Self.look([Self.agent: .complete([shared]), Self.helper: .complete([shared])]))
        let capped = run.look(5, Self.look([Self.agent: .complete([]), Self.helper: .stoppedAtCap([])]))
        #expect(capped.connectionEvents.map(\.summary) == ["updated 10"])
        // Each look after one that did not read everything says so with a gap, and nothing ends.
        let notReached = run.look(10, Self.look([Self.agent: .complete([]), Self.helper: .notRead]))
        #expect(notReached.connectionEvents.map(\.summary) == ["gap fellBehind"])
        // Read whole with the socket: sighted again.
        let read = run.look(15, Self.look([Self.agent: .complete([]), Self.helper: .complete([shared])]))
        #expect(read.connectionEvents.map(\.summary) == ["gap fellBehind", "updated 10"])
        #expect(run.state.openConnections.first?.lastSeen == Fixture.at(15))
        #expect(run.violations.isEmpty)
    }

    @Test func `a holder that cannot be read keeps the socket: another holder does not report it again`() {
        var run = Run()
        let shared = Fixture.connected(7)
        run.look(0, Self.look([Self.agent: .complete([shared]), Self.helper: .complete([])]))
        let outcome = run.look(5, Self.look([Self.agent: .failed(.refused), Self.helper: .complete([shared])]))
        #expect(outcome.connectionEvents.isEmpty)
        #expect(run.violations.isEmpty)
    }

    @Test func `a new process on a reused pid has new connections`() {
        var run = Run()
        run.look(0, Self.look([Self.helper: .complete([Fixture.connected(1)])]))
        let reused = Fixture.key(201, started: 99)
        let processes = [Self.processes()[0], Fixture.facts(reused, parent: Self.agent)]
        // Its own socket, to the same place: the old process's socket went with it.
        let outcome = run.look(5, Self.look([reused: .complete([Fixture.connected(2)])], processes: processes))
        #expect(outcome.connectionEvents.map(\.summary) == ["ended 10", "appeared 10"])
        #expect(run.state.openConnections.map(\.process) == [.known(reused)])
        #expect(run.violations.isEmpty)
    }
}
