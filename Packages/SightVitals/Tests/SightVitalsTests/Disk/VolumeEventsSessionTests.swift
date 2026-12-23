// SPDX-License-Identifier: Apache-2.0

import Dispatch
@testable import SightVitals
import Synchronization
import Testing

/// A DiskArbitration session as the volume watcher uses it, without the system: each session here is either refused
/// by an opening the test gives it or never started, so no session with the disk arbitration daemon is opened, and
/// nothing on the Mac is watched.
@Suite(.timeLimit(.minutes(10)))
struct VolumeEventsSessionTests {
    /// What a session did: how many times it called the handler, tried to open, and said it was refused.
    final class Counts: Sendable {
        let handled = Atomic(0)
        let opened = Atomic(0)
        let refused = Atomic(0)

        /// A session that counts into these, on `queue`, whose opening is always refused.
        func refusedSession(on queue: DispatchQueue) -> VolumeEventsSession {
            VolumeEventsSession(
                handler: { self.handled.add(1, ordering: .relaxed) },
                queue: queue,
                opening: refusal,
                onRefusal: { self.refused.add(1, ordering: .relaxed) }
            )
        }

        /// Events as the system's are made, one session for each watch on `queue`, whose openings are always refused
        /// and counted here. The handler is the watcher's, so its calls are not counted: it would ask for reads.
        func refusedSessions(on queue: DispatchQueue) -> VolumeEvents {
            VolumeEvents.sessions(on: queue, opening: refusal, onRefusal: { self.refused.add(1, ordering: .relaxed) })
        }

        private var refusal: VolumeEventsSession.Opener {
            {
                self.opened.add(1, ordering: .relaxed)
                return nil
            }
        }

        /// The three counts, in the order above.
        var all: [Int] {
            [handled.load(ordering: .relaxed), opened.load(ordering: .relaxed), refused.load(ordering: .relaxed)]
        }
    }

    /// Returns once everything put on `queue` before the call has run.
    static func drain(_ queue: DispatchQueue) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            queue.async { continuation.resume() }
        }
    }

    @Test func `a session the system refuses calls no handler, and says so once`() async {
        let queue = DispatchQueue(label: "test.volume-events")
        let counts = Counts()
        let session = counts.refusedSession(on: queue)
        session.start()
        await Self.drain(queue)
        // Handled, opened, refused.
        #expect(counts.all == [0, 1, 1])
        session.stop()
        await Self.drain(queue)
        #expect(counts.all == [0, 1, 1])
    }

    @Test func `stopping a session that was never started empties its context at once`() async {
        let queue = DispatchQueue(label: "test.volume-events")
        let counts = Counts()
        let session = counts.refusedSession(on: queue)
        let pointer = Unmanaged.passUnretained(session.context).toOpaque()
        // A callback hands back the context pointer, as DiskArbitration would.
        VolumeEventsSession.Context.call(from: pointer)
        #expect(counts.all == [1, 0, 0])
        session.stop()
        // Emptied before the stop returned, not later on the queue.
        VolumeEventsSession.Context.call(from: pointer)
        #expect(counts.all == [1, 0, 0])
        await Self.drain(queue)
        #expect(counts.all == [1, 0, 0])
    }
}
