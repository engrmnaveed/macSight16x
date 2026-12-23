// SPDX-License-Identifier: Apache-2.0

import Synchronization

/// A stream of events a fixture sends, which knows whether its one reader is done with all of them: a reader asks for
/// the next event only when it is done with the one before.
final class ReadStream<Event: Sendable>: Sendable {
    private let events: AsyncStream<Event>
    private let continuation: AsyncStream<Event>.Continuation
    private let counts = Mutex((sent: 0, asked: 0))

    init() {
        (events, continuation) = AsyncStream.makeStream(of: Event.self)
    }

    /// Whether the reader is done with every event sent, and asks for one more.
    var isRead: Bool {
        counts.withLock { $0.asked > $0.sent }
    }

    func send(_ event: Event) {
        counts.withLock { $0.sent += 1 }
        continuation.yield(event)
    }

    func finish() {
        continuation.finish()
    }

    /// What the reader is given.
    func reading() -> AsyncStream<Event> {
        AsyncStream(unfolding: {
            self.counts.withLock { $0.asked += 1 }
            return await self.events.first { _ in true }
        })
    }
}
