// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation

/// The waits of a page that is read again soon (`DaySoonAgain`), each of which ends when a test says so or its task is
/// cancelled. None goes by time that passes.
actor Pauses {
    /// How long each wait asked for was to be, in order.
    private(set) var asked: [Duration] = []

    private var last: AsyncStream<Void>.Continuation?
    private var waiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []

    /// The page's wait.
    func wait(for pause: Duration) async {
        asked.append(pause)
        for entry in waiters where entry.count <= asked.count {
            entry.waiter.finish()
        }
        waiters.removeAll { $0.count <= asked.count }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        last = continuation
        for await _ in stream {}
    }

    /// Returns once so many waits were asked for, or the waiting task is cancelled.
    func waitUntilAsked(_ count: Int) async {
        guard asked.count < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        waiters.append((count, continuation))
        for await _ in stream {}
    }

    /// Ends the wait that was asked for last.
    func endLast() {
        last?.finish()
    }

    /// What a page is given for its waits: these, or with none one that ends only as its task is cancelled, so that no
    /// test depends on how long a wait is.
    static func given(_ pauses: Pauses?) -> @Sendable (Duration) async -> Void {
        { pause in
            if let pauses {
                await pauses.wait(for: pause)
            } else {
                await AgentsDay.untilCancelled()
            }
        }
    }
}
