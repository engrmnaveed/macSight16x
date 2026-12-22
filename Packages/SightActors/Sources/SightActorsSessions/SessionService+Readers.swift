// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

extension SessionService {
    /// A reader the service knows: the subscription that owns it, while it lives, and its number in the seam.
    struct Registration {
        weak var owner: SessionSubscription<Recognizer>?
        let id: UInt64
    }

    /// The next event for a reader, waiting until there is one; `nil` once its task is cancelled or the service stops.
    func nextEvent(for subscription: SessionSubscription<Recognizer>) async -> SessionEvent? {
        let key = ObjectIdentifier(subscription)
        tasksAsking[key, default: 0] += 1
        let event = await waitForNextEvent(for: subscription)
        let others = (tasksAsking[key] ?? 1) - 1
        tasksAsking[key] = others > 0 ? others : nil
        // A reader that is cancelled or stopped is let go at once, by the last task that asks for its events: one
        // cancelled while another waits never lets the reader go under it.
        if event == nil, others == 0, let known = registrations.removeValue(forKey: key) {
            seam.unsubscribe(known.id)
        }
        return event
    }

    private func waitForNextEvent(for subscription: SessionSubscription<Recognizer>) async -> SessionEvent? {
        while !Task.isCancelled, !isStopped {
            let id = register(subscription)
            if let event = seam.next(for: id) {
                return event
            }
            await waitForEvents(id)
        }
        return nil
    }

    /// How many readers the service holds buffers for.
    var readerCount: Int {
        seam.readerCount
    }

    /// The reader's number, made with its opening the first time it asks. A number is never used twice.
    private func register(_ subscription: SessionSubscription<Recognizer>) -> UInt64 {
        let key = ObjectIdentifier(subscription)
        if let known = registrations[key] {
            if known.owner === subscription {
                return known.id
            }
            seam.unsubscribe(known.id)
        }
        let id = nextReader
        nextReader += 1
        registrations[key] = Registration(owner: subscription, id: id)
        seam.subscribe(id)
        return id
    }

    private func waitForEvents(_ id: UInt64) async {
        guard seam.isSubscribed(id), !seam.hasEvent(for: id), !isStopped else { return }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume()
                } else {
                    // Queued beside any other task that waits on the same stream, never in its place.
                    waiters[id, default: []].append(continuation)
                    resume(counters.readerWaits.increment())
                }
            }
        } onCancel: {
            Task { await self.resumeWaiter(id) }
        }
    }

    /// Lets every task that waits for this reader's next event go on; each asks again.
    func resumeWaiter(_ id: UInt64) {
        for continuation in waiters.removeValue(forKey: id) ?? [] {
            continuation.resume()
        }
    }

    /// Lets go of a reader whose stream is gone, unless its identifier went to a new subscription meanwhile.
    func release(_ key: ObjectIdentifier) {
        guard let known = registrations[key], known.owner == nil else { return }
        registrations[key] = nil
        seam.unsubscribe(known.id)
        resumeWaiter(known.id)
    }
}

/// One reader's place with the service, held by its stream: when the stream goes, so does the reader.
final class SessionSubscription<Recognizer: SessionAgentRecognizer>: Sendable {
    let service: SessionService<Recognizer>

    init(service: SessionService<Recognizer>) {
        self.service = service
    }

    deinit {
        let service = service
        let key = ObjectIdentifier(self)
        Task { await service.release(key) }
    }
}
