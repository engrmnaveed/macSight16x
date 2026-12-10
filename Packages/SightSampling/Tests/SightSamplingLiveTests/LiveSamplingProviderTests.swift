// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling
@testable import SightSamplingLive
import Testing

/// The provider on this Mac, with the live socket and signing readers, the live clock and read queue, and a process
/// list of the test's own processes only. It looks every second, at a loopback pair the test opens itself: nothing
/// leaves this Mac, and a failure names what was checked, never what was read.
@Suite(.tags(.live))
struct LiveSamplingProviderTests {
    static let watched = Attention(isWatched: true, focus: [])

    /// Takes connection events until `done` holds of what was taken; every event goes through the audit. The test's
    /// time limit ends a wait that never ends: the stream ends when its task is cancelled.
    static func take(
        _ iterator: inout AsyncStream<ConnectionEvent>.Iterator,
        audit: inout ConnectionStreamAudit,
        until done: ([ConnectionEvent]) -> Bool
    ) async -> [ConnectionEvent] {
        var taken: [ConnectionEvent] = []
        while !done(taken), let event = await iterator.next() {
            audit.check(event)
            taken.append(event)
        }
        return taken
    }

    /// A provider on the live readers, the live clock and read queue, listing the test's own processes only.
    static func provider(over tree: OwnTree) -> SamplingProvider {
        SamplingProvider(
            configuration: SamplingConfiguration(
                personUserID: LiveProcessReader.currentUserID,
                connectionIDBase: UUID()
            ),
            processes: OwnTreeReader(tree),
            sockets: LiveSocketReader(),
            signing: SigningQueue(reader: LiveSigningReader()),
            queue: SerialReadQueue(),
            clock: LiveSamplingClock()
        )
    }

    @Test(.timeLimit(.minutes(1)))
    func `a loopback pair is reported once each way, carried by its other holder, ended when closed`() async throws {
        let tree = OwnTree()
        let pair = try LiveSocketReaderTests.Pair()
        let child = try ChildProcess("/bin/sleep", ["30"], standardInput: pair.client)
        defer { child.stop() }
        tree.add(child.pid)
        let provider = Self.provider(over: tree)
        let events: AsyncStream<ConnectionEvent> = provider.events()
        var iterator = events.makeAsyncIterator()
        var audit = ConnectionStreamAudit(capabilities: .sampling)
        _ = await Self.take(&iterator, audit: &audit) { $0.count == 1 }
        await provider.setConnectionAttention(Self.watched)
        await provider.switchOn()
        let ours = { (event: ConnectionEvent, kind: String) -> Bool in
            switch (event, kind) {
            case let (.appeared(connection), "appeared"), let (.ended(connection), "ended"):
                connection.local == .known(pair.listening) || connection.remote == .known(pair.listening)
            default:
                false
            }
        }
        let opened = await Self.take(&iterator, audit: &audit) { taken in
            taken.count { ours($0, "appeared") } >= 2
        }
        let appeared = opened.compactMap { event -> ObservedConnection? in
            guard case let .appeared(connection) = event, ours(event, "appeared") else { return nil }
            return connection
        }
        expectQuietly(appeared.count == 2, "the pair is two connections; the child's copy of the socket is not a third")
        expectQuietly(appeared.contains { $0.direction == .known(.outbound) }, "one is outbound")
        expectQuietly(appeared.contains { $0.direction == .known(.inbound) }, "one is inbound")
        let own = Self.key(getpid())
        expectQuietly(
            appeared.allSatisfy { own != nil && $0.process == own.map { .known($0) } },
            "both under the test process"
        )
        // The test lets go of its three sockets; the child still holds the client's, so that connection goes on.
        pair.close()
        let closed = await Self.take(&iterator, audit: &audit) { taken in
            taken.count { ours($0, "ended") } >= 1
        }
        expectQuietly(
            closed.count { ours($0, "ended") } == 1,
            "only the accepted end ends while the child holds the other"
        )
        child.stop()
        let ended = await Self.take(&iterator, audit: &audit) { taken in
            taken.count { ours($0, "ended") } >= 1
        }
        expectQuietly(ended.count { ours($0, "ended") } == 1, "the client's end ends once no process holds it")
        expectQuietly(audit.violations.isEmpty, "the stream keeps its contract")
        await provider.switchOff()
    }

    @Test(.timeLimit(.minutes(1)))
    func `the provider reads who signed the programs it sees, and passes it on`() async throws {
        let tree = OwnTree()
        let child = try ChildProcess("/bin/sleep", ["30"])
        defer { child.stop() }
        tree.add(child.pid)
        let provider = Self.provider(over: tree)
        await provider.setProcessAttention(Attention(
            isWatched: true,
            focus: Set([Self.key(child.pid)].compactMap(\.self))
        ))
        await provider.switchOn()
        var signed = false
        let deadline = ContinuousClock.now + .seconds(10)
        while !signed, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(200))
            let state = await provider.state
            if case let .known(identity)? = state.runningProcesses.first(where: { $0.key.pid == child.pid })?.signing {
                signed = identity.validity == .anchoredToApple && identity.isPlatformBinary
            }
        }
        expectQuietly(signed, "the child's program reads as part of macOS, anchored to Apple, within a few looks")
        let looks = await provider.latestLook
        expectQuietly(looks?.processesListed == 2, "the list held the test process and its child")
        await provider.switchOff()
    }

    static func key(_ pid: Int32) -> ProcessKey? {
        try? LiveProcessReader(personUserID: LiveProcessReader.currentUserID).readProcess(pid).facts.get().key
    }
}
