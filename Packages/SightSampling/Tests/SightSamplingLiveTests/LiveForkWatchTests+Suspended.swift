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
}
