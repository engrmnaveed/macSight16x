// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightSampling
@testable import SightSamplingLive
import Testing

/// A source suspended after its event, until its notices are taken: an exit meanwhile is not lost, and a watch let go
/// meanwhile releases the source safely (architecture §16.9).
extension LiveForkWatchTests {
    @Test func `an exit while the source is suspended comes once the notices are taken, and ends the source`(
    ) async throws {
        guard let (shell, key) = try await Self.readyShell("read x; /usr/bin/true; read y; exit 0") else {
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
        try await eventually("the fork gave an event", standing: watch.standing) { watch.eventsHandled >= 1 }
        expectQuietly(watch.eventsHandled == 1, "the fork gave one event, and the source is suspended")
        // The shell exits while its source is suspended.
        let witness = try WatchWitness(of: key, beside: watch)
        shell.send("bye")
        try await shell.waitUntilExitedNotReaped()
        try await witness.waitFor(.exited(key), "the system told of the exit")
        expectQuietly(watch.eventsHandled == 1, "nothing came while the source was suspended")
        expectQuietly(watch.watchedCount == 1, "the source is still there")
        let first = watch.takeNotices().notices
        expectQuietly(first.contains(.forked(key)), "the event said the shell forked")
        try await Self.notices(from: watch, until: "the exit came once the notices were taken") {
            $0.contains(.exited(key))
        }
        expectQuietly(watch.watchedCount == 0, "the exit ended the source")
    }

    @Test func `a watch let go while one of its sources is suspended releases it safely`() async throws {
        guard let (shell, key) = try await Self.readyShell("read x; /usr/bin/true; read y") else {
            Issue.record("The shell did not start")
            return
        }
        defer { shell.stop() }
        weak var released: LiveForkWatch?
        let queue: DispatchQueue
        do {
            let watch = LiveForkWatch(personUserID: LiveProcessReader.currentUserID)
            released = watch
            queue = watch.queue
            guard watch.watch(key).failure == nil else {
                Issue.record("The shell could not be watched")
                return
            }
            shell.send("go")
            try await eventually("the fork gave an event", standing: watch.standing) { watch.eventsHandled >= 1 }
            expectQuietly(watch.eventsHandled == 1, "the fork gave one event, and the source is suspended")
        }
        // Releasing a suspended source would end the test process. The watch lets its source go with itself, and the
        // source is done with once the queue has run what its end put there: reaching the last line is the check.
        try await eventually("the watch was let go", standing: "It is still there.") { released == nil }
        try await LiveForkWatch.waitForTurn(of: queue, standing: "The watch is let go.")
    }
}
