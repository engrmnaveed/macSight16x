// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization

/// A clock the test moves by hand, whose sleepers wake when it reaches their deadline.
final class HandClock: Clock {
    struct Instant: InstantProtocol {
        var offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private struct Sleeper {
        let deadline: Instant
        let continuation: CheckedContinuation<Void, any Error>
    }

    private struct State {
        var now = Instant(offset: .zero)
        var sleepers: [UUID: Sleeper] = [:]
    }

    private let state = Mutex(State())

    let minimumResolution: Swift.Duration = .zero

    var now: Instant {
        state.withLock(\.now)
    }

    /// How long each sleeper still has to wait, the shortest first.
    var waiting: [Duration] {
        state.withLock { state in state.sleepers.values.map { state.now.duration(to: $0.deadline) }.sorted() }
    }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let isDue = state.withLock { state in
                    guard deadline > state.now else { return true }
                    state.sleepers[id] = Sleeper(deadline: deadline, continuation: continuation)
                    return false
                }
                if isDue {
                    continuation.resume()
                }
                // Cancelled before it slept: the handler found nothing to wake.
                if Task.isCancelled {
                    cancel(id)
                }
            }
        } onCancel: {
            cancel(id)
        }
    }

    private func cancel(_ id: UUID) {
        state.withLock { $0.sleepers.removeValue(forKey: id) }?.continuation.resume(throwing: CancellationError())
    }

    /// Moves the clock on and wakes every sleeper whose deadline it reached.
    func advance(by duration: Duration) {
        let woken = state.withLock { state in
            state.now = state.now.advanced(by: duration)
            let due = state.sleepers.filter { $0.value.deadline <= state.now }
            for id in due.keys {
                state.sleepers[id] = nil
            }
            return Array(due.values)
        }
        for sleeper in woken {
            sleeper.continuation.resume()
        }
    }
}

/// Waits until something is so, or ten seconds have passed. Returns whether it is.
func eventually(_ isSo: () async throws -> Bool) async rethrows -> Bool {
    for _ in 0 ..< 10000 {
        if try await isSo() {
            return true
        }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return false
}
