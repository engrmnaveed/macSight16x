// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightNet
import SightSampling
@testable import SightSamplingLive
import Testing

/// The live socket reader on this Mac. It reads only the test process, pid 1 (to see a refusal) and processes the test
/// starts, and asserts only on sockets the test opens itself on the loopback address: nothing leaves this Mac, and a
/// failure names what was checked, never what was read. The time limit only ends a wait for what never comes.
@Suite(.tags(.live), .timeLimit(.minutes(10)))
struct LiveSocketReaderTests {
    static let reader = LiveSocketReader()
    static let processes = LiveProcessReader(personUserID: LiveProcessReader.currentUserID)
    static let loopback = InternetAddress.ipv4(127, 0, 0, 1)

    static func key(_ pid: Int32) -> ProcessKey? {
        try? processes.readProcess(pid).facts.get().key
    }

    /// The sockets of a process, read whole, or `nil`.
    static func sockets(of key: ProcessKey) -> [SocketReading]? {
        guard case let .complete(list) = reader.readSockets(of: key, limit: .max).reading else { return nil }
        return list
    }

    /// The test's own pair: a listener, a client connected to it, and the connection the listener accepted.
    struct Pair {
        let listener: Int32
        let port: UInt16
        let client: Int32
        let clientPort: UInt16
        let accepted: Int32

        init(fromIPv6: Bool = false) throws {
            (listener, port) = try Loopback.listener()
            client = try Loopback.connect(to: port, fromIPv6: fromIPv6)
            accepted = try Loopback.accept(listener)
            clientPort = Loopback.localPort(of: client) ?? 0
        }

        func close() {
            Darwin.close(accepted)
            Darwin.close(client)
            Darwin.close(listener)
        }

        var listening: Endpoint {
            Endpoint(address: LiveSocketReaderTests.loopback, port: port)
        }

        var clientEnd: Endpoint {
            Endpoint(address: LiveSocketReaderTests.loopback, port: clientPort)
        }
    }

    @Test func `a loopback pair the test opens is seen once each way, and its listener is not a connection`() throws {
        let pair = try Pair()
        defer { pair.close() }
        guard let own = Self.key(getpid()), let list = Self.sockets(of: own) else {
            Issue.record("The test process's sockets could not be read whole")
            return
        }
        let listeners = list.filter { $0.state == .listening && $0.local == pair.listening }
        let outbound = list.filter { $0.state == .connected(remote: pair.listening) && $0.local == pair.clientEnd }
        let inbound = list.filter { $0.state == .connected(remote: pair.clientEnd) && $0.local == pair.listening }
        expectQuietly(listeners.count == 1 && outbound.count == 1 && inbound.count == 1, "each socket is read once")
        expectQuietly(list.allSatisfy { $0.transport == .tcp || $0.local != pair.listening }, "the pair is TCP")
        expectQuietly(
            Set(listeners.map(\.handle) + outbound.map(\.handle) + inbound.map(\.handle)).count == 3,
            "three sockets, three handles"
        )
        // Direction from the same process's listeners: the client's end is outbound, the accepted one inbound.
        let found = list.filter { $0.state == .listening }
        expectQuietly(outbound.allSatisfy { DirectionRule.direction(
            transport: .tcp, local: $0.local, listeners: found
        ) == .outbound }, "the client's end is outbound")
        expectQuietly(inbound.allSatisfy { DirectionRule.direction(
            transport: .tcp, local: $0.local, listeners: found
        ) == .inbound }, "the accepted end is inbound")
    }

    @Test func `the pass reports the pair as two connections, one outbound and one inbound, and not the listener`(
    ) throws {
        let pair = try Pair()
        defer { pair.close() }
        guard let own = try? Self.processes.readProcess(getpid()).facts.get(),
              let list = Self.sockets(of: own.key)
        else {
            Issue.record("The test process could not be read")
            return
        }
        var state = SamplingState(configuration: SamplingConfiguration(
            personUserID: LiveProcessReader.currentUserID,
            connectionIDBase: UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 0))
        ))
        let outcome = state.look(
            at: Date(timeIntervalSince1970: 1_796_000_000),
            causes: [],
            found: LookFindings(
                processes: .success(ProcessList(
                    processes: [ProcessReading(pid: own.key.pid, facts: .success(own))],
                    isComplete: false
                )),
                signing: [:],
                sockets: [own.key: .complete(list)]
            )
        )
        let ours = outcome.connectionEvents.compactMap { event -> ObservedConnection? in
            guard case let .appeared(connection) = event,
                  connection.local == .known(pair.listening) || connection.remote == .known(pair.listening)
            else { return nil }
            return connection
        }
        expectQuietly(ours.count == 2, "the pair is two connections, and the listener none")
        expectQuietly(
            ours.contains { $0.direction == .known(.outbound) && $0.remote == .known(pair.listening) },
            "the client's end is reported outbound"
        )
        expectQuietly(
            ours.contains { $0.direction == .known(.inbound) && $0.local == .known(pair.listening) },
            "the accepted end is reported inbound"
        )
        expectQuietly(ours.allSatisfy { $0.process == .known(own.key) }, "both under the test process")
        let violations = ConnectionStreamAudit.violations(
            in: [.resynchronized] + outcome.connectionEvents,
            capabilities: .sampling,
            finished: true
        )
        expectQuietly(violations.isEmpty, "the look keeps the stream contract")
    }

    @Test func `a socket whose loopback connect was refused is no connection, and its process stays readable`() throws {
        // The client's own port: the test's connected socket holds it, so no listener can, and a connect is refused.
        let pair = try Pair()
        defer { pair.close() }
        let refused: Int32
        switch try Loopback.refused(to: pair.clientPort) {
        case let .refused(descriptor):
            refused = descriptor
        case let .notRefused(reason):
            // Nothing to read: this system did not refuse the connect within the time allowed.
            try Test.cancel(reason)
        }
        defer { Darwin.close(refused) }
        guard let own = Self.key(getpid()) else {
            Issue.record("The test process could not be read")
            return
        }
        // The refused socket's own record, read and classified by the reader's rules: whatever else the test process
        // holds, this one is in the closed state, and is neither a listener nor a connection.
        guard case let .success(.socket(record)) = LiveSocketCalls().socket(of: own.pid, descriptor: refused) else {
            Issue.record("The refused socket's record could not be read")
            return
        }
        expectQuietly(record.detail == .tcp(.closed), "the refused socket is in the closed state")
        guard case let .success(reading?) = SocketRead<LiveSocketCalls, LiveProcessCalls>.reading(of: record) else {
            Issue.record("The refused socket's record did not check out")
            return
        }
        expectQuietly(reading.state == .other, "the refused socket is neither a listener nor a connection")
        let read = Self.reader.readSockets(of: own, limit: .max)
        guard case let .complete(list) = read.reading else {
            Issue.record("A closed socket made the test process's sockets unreadable")
            return
        }
        expectQuietly(
            list.count { $0.local == pair.listening && $0.state == .connected(remote: pair.clientEnd) } == 1,
            "the pair's accepted end is read as before"
        )
        expectQuietly(
            list.count { $0.local == pair.clientEnd && $0.state == .connected(remote: pair.listening) } == 1,
            "the pair's client is read as before"
        )
    }

    @Test func `an IPv6 socket that speaks IPv4 is read with IPv4 addresses (Verify: insi_vflag)`() throws {
        let pair = try Pair(fromIPv6: true)
        defer { pair.close() }
        guard let own = Self.key(getpid()), let list = Self.sockets(of: own) else {
            Issue.record("The test process's sockets could not be read whole")
            return
        }
        let outbound = list
            .filter { $0.state == .connected(remote: pair.listening) && $0.local.port == pair.clientPort }
        expectQuietly(outbound.count == 1, "the mapped socket is read once, as IPv4 to the listener")
        expectQuietly(outbound.allSatisfy { $0.local.address == Self.loopback }, "its own end reads as IPv4 too")
    }

    @Test func `a socket a child holds too is read in both, with one handle (Verify: soi_so)`() throws {
        let pair = try Pair()
        defer { pair.close() }
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest], standardInput: pair.client)
        defer { child.stop() }
        guard let own = Self.key(getpid()), let mine = Self.sockets(of: own),
              let childKey = Self.key(child.pid), let theirs = Self.sockets(of: childKey)
        else {
            Issue.record("The test process's or the child's sockets could not be read whole")
            return
        }
        let held = { (list: [SocketReading]) in
            list.filter { $0.state == .connected(remote: pair.listening) && $0.local == pair.clientEnd }
        }
        expectQuietly(held(mine).count == 1 && held(theirs).count == 1, "both hold the client's socket")
        expectQuietly(held(mine).map(\.handle) == held(theirs).map(\.handle), "one socket, one handle")
        expectQuietly(theirs.count == 1, "the child holds that socket and no other")
    }

    @Test func `a process that has exited reads gone, and another account's process refused`() async throws {
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
        guard let childKey = Self.key(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        kill(child.pid, SIGKILL)
        await expectQuietly(child.waitUntilExitedNotReaped(), "the child exited")
        expectQuietly(Self.reader.readSockets(of: childKey, limit: .max).reading == .failed(.gone), "a zombie is gone")
        child.reap()
        expectQuietly(Self.reader.readSockets(of: childKey, limit: .max).reading == .failed(.gone), "a reaped one too")
        if LiveProcessReader.currentUserID != 0, let launchd = Self.key(1) {
            expectQuietly(
                Self.reader.readSockets(of: launchd, limit: .max).reading == .failed(.refused),
                "pid 1's sockets are refused"
            )
        }
    }
}
