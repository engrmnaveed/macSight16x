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
/// never what was read. The time limit only ends a wait for what never comes.
@Suite(.tags(.live), .timeLimit(.minutes(10)))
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

    /// A shell that runs `script` (fixed text) once it says it is ready, and its key, or `nil` if it did not start.
    /// `/bin/sh` may replace its program once as it starts: the script runs after that, so a watch begun once it is
    /// ready sees only what the script does, however long the start took on a busy machine.
    static func readyShell(_ script: String) async throws -> (ChildProcess, ProcessKey)? {
        let shell = try ChildProcess("/bin/sh", ["-c", "echo ready; " + script], keepingOutput: true)
        guard await shell.waitForLine("ready"), let key = key(shell.pid) else {
            shell.stop()
            return nil
        }
        return (shell, key)
    }

    /// Takes notices until `done` holds of all taken, or the test's time limit has cancelled the test.
    static func notices(
        from watch: LiveForkWatch,
        until done: ([ForkNotice]) -> Bool
    ) async -> [ForkNotice] {
        var taken: [ForkNotice] = []
        _ = await eventually {
            taken += watch.takeNotices().notices
            return done(taken)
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
        guard let (shell, key) = try await Self.readyShell("read x; /bin/sleep 0; exec /bin/sleep 0.1") else {
            Issue.record("The shell did not start")
            return
        }
        defer { shell.stop() }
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
        // The shell says when it has forked once, and when it has forked forty times more: the test counts events
        // between those points, never against how long the forks take.
        guard let (shell, key) = try await Self.readyShell(
            "read x; /usr/bin/true; echo forked; read y; i=0; while [ $i -lt 40 ]; do /usr/bin/true; "
                + "i=$((i+1)); done; echo done; read z"
        ) else {
            Issue.record("The shell did not start")
            return
        }
        defer { shell.stop() }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        guard watch.watch(key).failure == nil else {
            Issue.record("The shell could not be watched")
            return
        }
        shell.send("go")
        await expectQuietly(shell.waitForLine("forked"), "the shell forked once")
        await expectQuietly(eventually { watch.eventsHandled >= 1 }, "the fork gave an event")
        // Forty children, one after another, all after the first event, with nobody taking the notices.
        shell.send("more")
        await expectQuietly(shell.waitForLine("done"), "the shell forked forty times more")
        // Time for a source that was not suspended to hand the watch the forks' events.
        try await Task.sleep(for: .milliseconds(200))
        expectQuietly(watch.eventsHandled == 1, "one event until the notices are taken")
        let first = watch.takeNotices().notices
        expectQuietly(first.contains(.forked(key)), "the event said the shell forked")
        // Taken, the source gives what it merged meanwhile as one more event; the shell forks no more.
        let merged = await Self.notices(from: watch) { !$0.isEmpty }
        expectQuietly(merged.contains(.forked(key)), "the forks meanwhile came merged")
        expectQuietly(watch.eventsHandled == 2, "the forks meanwhile came as one event")
        watch.stopWatching(key)
        expectQuietly(watch.watchedCount == 0, "a source suspended is stopped")
    }

    /// The call the product makes, with its own wait and the most it allows: the registration comes, the watch is kept
    /// and the process's exit comes from it. On a busy Mac a try can end before its registration comes, as it can in
    /// the product, which tries again after its next look; so this tries until one is in time, and does not ask how
    /// many tries that took.
    @Test func `a watch started as the product starts it is kept, and gives the exit`() async throws {
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        guard let key = Self.key(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        let started = await eventually {
            watch.watch(key, waitingAtMost: LiveForkWatch.registrationWait).failure == nil
        }
        expectQuietly(started, "a watch registered in time says it started")
        expectQuietly(watch.watchedCount == 1, "and is kept")
        kill(child.pid, SIGKILL)
        let taken = await Self.notices(from: watch) { $0.contains(.exited(key)) }
        expectQuietly(taken.contains(.exited(key)), "the exit came as a notice")
    }

    /// What a watch allows its wait, given to a stand-in for the wait: the time asked, at most 100 ms and never less
    /// than none. How long the system takes to register it, which a busy Mac decides, is not asked.
    @Test func `a watch waits for its registration no longer than it is allowed`() throws {
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        guard let key = Self.key(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        var allowed: [DispatchTimeInterval] = []
        for wait in [Duration.milliseconds(50), .milliseconds(100), .seconds(1), .zero, .milliseconds(-1)] {
            let started = watch.watch(key, waitingAtMost: wait) { _, _, atMost in
                allowed.append(atMost)
                return .timedOut
            }
            expectQuietly(started.failure == .notSupported, "a watch not registered in time says so")
            expectQuietly(watch.watchedCount == 0, "and is not kept")
        }
        let most = DispatchTimeInterval.milliseconds(100)
        expectQuietly(allowed == [.milliseconds(50), most, most, .nanoseconds(0), .nanoseconds(0)], "the time allowed")
        // One whose registration comes is kept.
        expectQuietly(watch.watch(key).failure == nil, "a watch registered in time is kept")
        expectQuietly(watch.watchedCount == 1, "once")
        watch.stopWatching(key)
    }

    /// The live wait itself, on a registration that cannot come: the watch's queue, which would hand it over, is held.
    /// The watch must give up with no help. It runs on a thread of its own, so that a wait without end fails at the
    /// test's time limit, which lets the queue go, and does not hang the run.
    @Test func `a watch whose registration does not come gives up, and says how long it waited`() async throws {
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
        defer { child.stop() }
        guard let key = Self.key(child.pid) else {
            Issue.record("The child could not be read")
            return
        }
        let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
        let result = Mutex<WatchStart?>(nil)
        watch.queue.suspend()
        Thread.detachNewThread {
            let started = watch.watch(key, waitingAtMost: .milliseconds(50))
            result.withLock { $0 = started }
        }
        await expectQuietly(eventually { result.withLock { $0 != nil } }, "it gave up")
        let started = result.withLock { $0 }
        watch.queue.resume()
        expectQuietly(started?.failure == .notSupported, "it says it was not registered in time")
        // Only the least it can have waited: how much later the thread ran again is the Mac's doing.
        expectQuietly(started.map { $0.waited >= .milliseconds(49) } == true, "it says how long it waited")
        expectQuietly(watch.watchedCount == 0, "it is not kept")
    }

    @Test func `a process that exited, or a key its pid no longer holds, cannot be watched`() async throws {
        let child = try ChildProcess("/bin/sleep", [ChildProcess.outlastingTheTest])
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
        try await Task.sleep(for: .milliseconds(300))
        let taken = watch.takeNotices().notices
        expectQuietly(taken.allSatisfy { $0 == .exited(key) || $0 == .exited(stale) }, "only exits came")
    }

    @Test func `a process no longer watched gives no notices`() async throws {
        guard let (shell, key) = try await Self.readyShell("read x; /bin/sleep 0; read y") else {
            Issue.record("The shell did not start")
            return
        }
        defer { shell.stop() }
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
}

extension LiveForkWatch {
    /// Starts watching a process, waiting for its registration as long as a busy Mac takes: the minute only ends a wait
    /// for one that never comes.
    func watch(_ key: ProcessKey) -> WatchStart {
        watch(key, waitingAtMost: Self.registrationWait) { registered, began, _ in
            registered.wait(timeout: began + .seconds(60))
        }
    }
}
