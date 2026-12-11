// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
@testable import SightSamplingLive
import Synchronization
import Testing

/// The live fork watch on this Mac, on processes the test starts itself (`/bin/sh`, `/bin/sleep`, `/usr/bin/curl`
/// against a listener of the test's own on 127.0.0.1): nothing leaves this Mac, and a failure names what was checked,
/// never what was read.
@Suite(.tags(.live))
struct LiveForkWatchTests {
    static let processes = LiveProcessReader(personUserID: LiveProcessReader.currentUserID)

    static func key(_ pid: Int32) -> ProcessKey? {
        try? processes.readProcess(pid).facts.get().key
    }

    /// Why a watch could not start, or `nil` when it did.
    static func failure(_ started: WatchStart) -> ReadFailure? {
        started.failure
    }

    /// Counts the wakes a watch gives.
    final class Wakes: Sendable {
        private let count = Mutex(0)

        func wake() {
            count.withLock { $0 += 1 }
        }

        var value: Int {
            count.withLock { $0 }
        }
    }

    /// Takes notices until `done` holds of all taken, for up to `limit`.
    static func notices(
        from watch: LiveForkWatch,
        for limit: Duration = .seconds(5),
        until done: ([ForkNotice]) -> Bool
    ) async -> [ForkNotice] {
        var taken: [ForkNotice] = []
        for _ in 0 ..< Int(limit / .milliseconds(10)) where !done(taken) {
            taken += watch.takeNotices().notices
            try? await Task.sleep(for: .milliseconds(10))
        }
        return taken + watch.takeNotices().notices
    }

    @Test func `the live provider's rounds and the watch's notices run at the default quality of service`() async {
        let provider = SamplingProvider.live()
        let qualityOfService = await provider.roundQueue.perform { qos_class_self() }
        #expect(qualityOfService == QOS_CLASS_DEFAULT)
        #expect(LiveForkWatch(personUserID: LiveProcessReader.currentUserID).queue.qos == .default)
    }

    @Test func `a watched shell's fork, exec and exit come as notices, with a wake when none waited`() async throws {
        let shell = try ChildProcess("/bin/sh", ["-c", "read x; /bin/sleep 0; exec /bin/sleep 0.1"])
        defer { shell.stop() }
        // The shell may replace its program once as it starts: watch it once that is done.
        try await Task.sleep(for: .milliseconds(100))
        guard let key = Self.key(shell.pid) else {
            Issue.record("The shell could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        let wakes = Wakes()
        watch.setWake { wakes.wake() }
        guard watch.watch(key).failure == nil else {
            Issue.record("The shell could not be watched")
            return
        }
        #expect(watch.watchedCount == 1)
        shell.send("go")
        let taken = await Self.notices(from: watch) { $0.contains(.exited(key)) }
        expectQuietly(taken.contains(.forked(key)), "the fork came as a notice")
        expectQuietly(taken.contains(.execed(key)), "the exec came as a notice")
        expectQuietly(taken.last == .exited(key), "the exit came last")
        expectQuietly(Set(taken).count == taken.count, "each notice came once")
        expectQuietly(wakes.value >= 1, "a notice woke the provider")
        expectQuietly(watch.watchedCount == 0, "the exit ended the source")
    }

    @Test func `a process that forks again and again while its notices wait gives one event until they are taken`(
    ) async throws {
        let shell = try ChildProcess("/bin/sh", [
            "-c",
            "read x; i=0; while [ $i -lt 40 ]; do /usr/bin/true; "
                + "i=$((i+1)); done; read y",
        ])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        guard let key = Self.key(shell.pid) else {
            Issue.record("The shell could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        guard watch.watch(key).failure == nil else {
            Issue.record("The shell could not be watched")
            return
        }
        shell.send("go")
        // Forty children, one after another, with nobody taking the notices.
        for _ in 0 ..< 300 where (try? LiveProcessCalls().childIDs(of: shell.pid).get().isEmpty) == false
            || watch.eventsHandled == 0
        {
            try? await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(200))
        expectQuietly(watch.eventsHandled == 1, "one event until the notices are taken")
        let first = watch.takeNotices().notices
        expectQuietly(first.contains(.forked(key)), "the event said the shell forked")
        // Taken, the source gives what it merged meanwhile as one more event.
        let merged = await Self.notices(from: watch, for: .seconds(1)) { !$0.isEmpty }
        expectQuietly(merged.contains(.forked(key)), "the forks meanwhile came merged")
        expectQuietly(watch.eventsHandled == 2, "the forks meanwhile came as one event")
        watch.stopWatching(key)
        expectQuietly(watch.watchedCount == 0, "a source suspended is stopped")
    }

    @Test func `an exit while the source is suspended comes once the notices are taken, and ends the source`(
    ) async throws {
        let shell = try ChildProcess("/bin/sh", ["-c", "read x; /usr/bin/true; read y; exit 0"])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        guard let key = Self.key(shell.pid) else {
            Issue.record("The shell could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        guard watch.watch(key).failure == nil else {
            Issue.record("The shell could not be watched")
            return
        }
        shell.send("go")
        try await Task.sleep(for: .milliseconds(300))
        expectQuietly(watch.eventsHandled == 1, "the fork gave one event, and the source is suspended")
        // The shell exits while its source is suspended.
        shell.send("bye")
        await expectQuietly(shell.waitUntilExitedNotReaped(), "the shell exited")
        try await Task.sleep(for: .milliseconds(300))
        expectQuietly(watch.eventsHandled == 1, "nothing came while the source was suspended")
        expectQuietly(watch.watchedCount == 1, "the source is still there")
        let first = watch.takeNotices().notices
        expectQuietly(first.contains(.forked(key)), "the event said the shell forked")
        let rest = await Self.notices(from: watch, for: .seconds(2)) { $0.contains(.exited(key)) }
        expectQuietly(rest.contains(.exited(key)), "the exit came once the notices were taken")
        expectQuietly(watch.watchedCount == 0, "the exit ended the source")
    }

    @Test func `a watch let go while one of its sources is suspended releases it safely`() async throws {
        let shell = try ChildProcess("/bin/sh", ["-c", "read x; /usr/bin/true; read y"])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        guard let key = Self.key(shell.pid) else {
            Issue.record("The shell could not be read")
            return
        }
        do {
            let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
            guard watch.watch(key).failure == nil else {
                Issue.record("The shell could not be watched")
                return
            }
            shell.send("go")
            try await Task.sleep(for: .milliseconds(300))
            expectQuietly(watch.eventsHandled == 1, "the fork gave one event, and the source is suspended")
        }
        // Releasing a suspended source would end the test process: reaching this line is the check.
        try await Task.sleep(for: .milliseconds(200))
    }

    @Test func `a watch waits for its registration no longer than it is allowed, and says how long it waited`() throws {
        let child = try ChildProcess("/bin/sleep", ["30"])
        defer { child.stop() }
        guard let key = Self.key(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        let started = watch.watch(key, waitingAtMost: .milliseconds(50))
        expectQuietly(started.failure == nil, "a watch allowed 50 ms is registered")
        expectQuietly(started.waited <= .milliseconds(60), "it waited no longer than allowed")
        watch.stopWatching(key)
    }

    @Test func `a process that exited, or a key its pid no longer holds, cannot be watched`() async throws {
        let child = try ChildProcess("/bin/sleep", ["30"])
        guard let key = Self.key(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        let stale = ProcessKey(pid: key.pid, startMicroseconds: key.startMicroseconds - 1)
        expectQuietly(Self.failure(watch.watch(stale)) == .gone, "a key the pid no longer holds is gone")
        kill(child.pid, SIGKILL)
        await expectQuietly(child.waitUntilExitedNotReaped(), "the child exited")
        expectQuietly(Self.failure(watch.watch(key)) == .gone, "a process exited and not reaped is gone")
        child.reap()
        expectQuietly(Self.failure(watch.watch(key)) == .gone, "a process reaped is gone")
        expectQuietly(watch.watchedCount == 0, "nothing is left watched")
        let taken = await Self.notices(from: watch, for: .milliseconds(300)) { _ in false }
        expectQuietly(taken.allSatisfy { $0 == .exited(key) || $0 == .exited(stale) }, "only exits came")
    }

    @Test func `a process no longer watched gives no notices`() async throws {
        let shell = try ChildProcess("/bin/sh", ["-c", "read x; /bin/sleep 0; read y"])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        guard let key = Self.key(shell.pid) else {
            Issue.record("The shell could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        guard watch.watch(key).failure == nil else {
            Issue.record("The shell could not be watched")
            return
        }
        expectQuietly(Self.failure(watch.watch(key)) == nil, "watching it again changes nothing")
        watch.stopWatching(key)
        _ = watch.takeNotices()
        shell.send("go")
        try await Task.sleep(for: .milliseconds(300))
        expectQuietly(watch.takeNotices().notices.isEmpty, "no notice came after the watch stopped")
    }

    @Test(.timeLimit(.minutes(1)))
    func `the provider reports a child of its focus that connects and exits between looks`() async throws {
        let listener = try HoldingListener(hold: .milliseconds(200))
        defer { listener.stop() }
        let tree = OwnTree(descendantsToo: true)
        let address = "http://127.0.0.1:\(listener.port)/"
        let shell = try ChildProcess("/bin/sh", [
            "-c", "read x; /usr/bin/curl -q -s -o /dev/null -m 2 \(address); read y",
        ])
        defer { shell.stop() }
        try await Task.sleep(for: .milliseconds(100))
        tree.add(shell.pid)
        guard let shellKey = Self.key(shell.pid) else {
            Issue.record("The shell could not be read")
            return
        }
        let provider = Measure.provider(
            over: tree,
            forkWatch: LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        )
        await provider.setProcessAttention(Attention(isWatched: false, focus: [shellKey]))
        let processEvents: AsyncStream<ProcessEvent> = provider.events()
        let connectionEvents: AsyncStream<ConnectionEvent> = provider.events()
        var processIterator = processEvents.makeAsyncIterator()
        var connectionIterator = connectionEvents.makeAsyncIterator()
        _ = await processIterator.next()
        _ = await connectionIterator.next()
        await provider.switchOn()
        while await provider.forkWatchCounts.rounds < 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        let sent = ContinuousClock.now
        shell.send("go")
        let remote = Endpoint(address: .ipv4(127, 0, 0, 1), port: listener.port)
        let connection = await Self.first(to: remote, in: &connectionIterator)
        let seenAfter = ContinuousClock.now - sent
        guard let connection, case let .known(child) = connection.process else {
            Issue.record("The child's connection was not reported")
            return
        }
        expectQuietly(child != shellKey, "the connection is the child's, not the shell's")
        expectQuietly(seenAfter < .seconds(2), "it was reported long before the next look")
        let (childRecord, exited) = await Self.life(of: child, in: &processIterator)
        expectQuietly(childRecord?.parent == .known(shellKey), "the child names the shell as its parent")
        expectQuietly(childRecord?.firstSeen ?? .distantFuture <= connection.firstSeen, "the child came first")
        expectQuietly(exited, "the child's exit was reported")
        await provider.switchOff()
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

extension LiveForkWatch {
    /// Starts watching a process, waiting for its registration as long as one watch may.
    func watch(_ key: ProcessKey) -> WatchStart {
        watch(key, waitingAtMost: .milliseconds(100))
    }
}
