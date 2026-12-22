// SPDX-License-Identifier: Apache-2.0

/// What tests ask of the service: what it has done, and to wait until it has. A wait ends when its count is reached,
/// when the service stops while it waits, and when the waiting task is cancelled, so that a test's time limit ends a
/// test hung in one. One begun after the service stopped, for a count not reached, ends only when its task is
/// cancelled.
extension SessionService {
    /// How many events the service has taken from the provider.
    var eventsTaken: Int {
        counters.taken.count
    }

    /// How many times the service settled a quiet stream.
    var quietSettles: Int {
        counters.settles.count
    }

    /// How many times the quiet task has woken.
    var quietWakes: Int {
        counters.quietWakes.count
    }

    /// Whether a task waits for the stream to go quiet.
    var waitsForQuiet: Bool {
        quietTask != nil
    }

    /// The seam as it stands.
    var state: SessionSeam<Recognizer> {
        seam
    }

    /// How many tasks wait for this reader's next event.
    func waitingTasks(of id: UInt64) -> Int {
        waiters[id]?.count ?? 0
    }

    /// How many tasks wait on one of the counts.
    var tasksWaitingOnCounts: Int {
        counters.waiting
    }

    /// Waits until the service has taken `count` events from the provider.
    func waitUntilTaken(_ count: Int) async {
        await wait(for: count, of: \.taken)
    }

    /// Waits until the service has settled a quiet stream `count` times.
    func waitUntilQuietSettles(_ count: Int) async {
        await wait(for: count, of: \.settles)
    }

    /// Waits until the quiet task has woken `count` times.
    func waitUntilQuietWakes(_ count: Int) async {
        await wait(for: count, of: \.quietWakes)
    }

    /// Waits until `count` rounds of sending attention have ended.
    func waitUntilAttentionRounds(_ count: Int) async {
        await wait(for: count, of: \.attentionRounds)
    }

    /// Waits until readers' tasks have begun to wait for an event `count` times.
    func waitUntilReaderWaits(_ count: Int) async {
        await wait(for: count, of: \.readerWaits)
    }

    private func wait(for count: Int, of counter: WritableKeyPath<ServiceCounters, ServiceCounter> & Sendable) async {
        let id = counters.nextWaiter
        counters.nextWaiter += 1
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume()
                } else {
                    counters[keyPath: counter].wait(for: count, as: id, continuation)?.resume()
                }
            }
        } onCancel: {
            Task { await self.release(id, of: counter) }
        }
    }

    private func release(_ id: UInt64, of counter: WritableKeyPath<ServiceCounters, ServiceCounter> & Sendable) {
        counters[keyPath: counter].release(id)?.resume()
    }
}
