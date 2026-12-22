// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
@testable import SightSamplingLive
import Testing

/// The provider over the live fork watch, on the test's clock.
extension LiveForkWatchTests {
    /// The provider's clock is the test's, so the next look, five seconds on, never comes: what is reported after the
    /// first look is the fork watch's. The child connects, and exits, in its own time: the clock moves on, by one slot
    /// of the fork watch's grid, only once it has. So each step is one round, whose finds are there when it ends, and
    /// the test waits for no event that has not been sent.
    @Test func `the provider reports a child of its focus that connects and exits between looks`() async throws {
        let listener = try HoldingListener(hold: nil)
        defer { listener.stop() }
        let address = "http://127.0.0.1:\(listener.port)/"
        guard let (shell, shellKey) = try await Self.readyShell(
            "read x; /usr/bin/curl -q -s -o /dev/null -m 600 \(address); echo done; read y"
        ) else {
            Issue.record("The shell did not start")
            return
        }
        defer { shell.stop() }
        let tree = OwnTree(descendantsToo: true)
        tree.add(shell.pid)
        let clock = HandClock()
        let provider = Measure.provider(over: tree, clock: clock, forkWatch: PatientWatch())
        await provider.setProcessAttention(Attention(isWatched: false, focus: [shellKey]))
        let processEvents: AsyncStream<ProcessEvent> = provider.events()
        let connectionEvents: AsyncStream<ConnectionEvent> = provider.events()
        var processIterator = processEvents.makeAsyncIterator()
        var connectionIterator = connectionEvents.makeAsyncIterator()
        _ = await processIterator.next()
        _ = await connectionIterator.next()
        await provider.switchOn()
        await expectQuietly(eventually { await provider.looksCompleted == 1 }, "the first look completed")
        await expectQuietly(Self.round(of: provider, on: clock), "the round after it ran")
        await expectQuietly(provider.forkWatchState.watched[shellKey] != nil, "the shell is watched")

        shell.send("go")
        await expectQuietly(eventually { listener.accepted == 1 }, "the child connected")
        await expectQuietly(Self.round(of: provider, on: clock), "the fork gave a round")
        let remote = Endpoint(address: .ipv4(127, 0, 0, 1), port: listener.port)
        guard await provider.state.openConnections.contains(where: { $0.remote == .known(remote) }),
              let connection = await Self.first(to: remote, in: &connectionIterator),
              case let .known(child) = connection.process
        else {
            Issue.record("The child's connection was not reported")
            return
        }
        expectQuietly(child != shellKey, "the connection is the child's, not the shell's")

        listener.letGo()
        await expectQuietly(shell.waitForLine("done"), "the child exited")
        await expectQuietly(Self.round(of: provider, on: clock), "a round followed the exit")
        guard await !provider.state.runningProcesses.contains(where: { $0.key == child }) else {
            Issue.record("The child's exit was not reported")
            return
        }
        let (childRecord, exited) = await Self.life(of: child, in: &processIterator)
        expectQuietly(childRecord?.parent == .known(shellKey), "the child names the shell as its parent")
        expectQuietly(childRecord?.firstSeen ?? .distantFuture <= connection.firstSeen, "the child came first")
        expectQuietly(exited, "the child's exit was reported")
        await expectQuietly(provider.looksCompleted == 1, "all of it came between two looks")
        await provider.switchOff()
    }

    /// Moves the clock on by one slot of the fork watch's grid, on which it runs one round at most, and gives whether
    /// that round has ended.
    static func round(of provider: SamplingProvider, on clock: HandClock) async -> Bool {
        let before = await provider.forkWatchCounts.rounds
        clock.advance(by: ForkPolling.fastInterval)
        return await eventually { await provider.forkWatchCounts.rounds > before }
    }

    /// The live watch, given however long a busy Mac takes to register a process.
    struct PatientWatch: ForkWatch {
        let base = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)

        func watch(_ process: ProcessKey, waitingAtMost _: Duration) -> WatchStart {
            WatchStart(failure: base.watch(process).failure, waited: .zero)
        }

        func stopWatching(_ process: ProcessKey) {
            base.stopWatching(process)
        }

        func takeNotices() -> ForkNotices {
            base.takeNotices()
        }

        func setWake(_ wake: @escaping @Sendable () -> Void) {
            base.setWake(wake)
        }
    }

    /// The first connection to `remote` the stream reports.
    static func first(
        to remote: Endpoint,
        in iterator: inout AsyncStream<ConnectionEvent>.Iterator
    ) async -> ObservedConnection? {
        while let event = await iterator.next() {
            if case let .appeared(found) = event, found.remote == .known(remote) {
                return found
            }
        }
        return nil
    }

    /// The record a process stream first reported for `key`, and whether it went on to report its exit.
    static func life(
        of key: ProcessKey,
        in iterator: inout AsyncStream<ProcessEvent>.Iterator
    ) async -> (ObservedProcess?, Bool) {
        var record: ObservedProcess?
        while let event = await iterator.next() {
            switch event {
            case let .appeared(process) where process.key == key: record = process
            case let .exited(process) where process.key == key: return (record, true)
            default: break
            }
        }
        return (record, false)
    }
}
