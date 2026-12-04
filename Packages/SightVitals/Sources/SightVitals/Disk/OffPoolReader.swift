// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import Synchronization

/// Runs blocking reads one at a time on a queue of its own, off the shared cooperative pool, so that a read that never
/// returns costs one thread and nothing more.
///
/// A caller whose task is cancelled gets `SampleFailure.readFailed` at once, whether its read has begun or not. A read
/// that has begun cannot be stopped: it finishes on the queue and its result is dropped. While a read is outstanding,
/// every other read fails at once with `SampleFailure.readFailed` rather than waiting behind it.
final class OffPoolReader: Sendable {
    private let queue: DispatchQueue
    private let isBusy = Mutex(false)

    /// Makes a reader with a serial queue of its own, named `label`.
    init(label: String) {
        queue = DispatchQueue(label: label, qos: .utility)
    }

    /// Runs `work` on the queue and returns what it returned, or fails at once as the type describes.
    func run<Value: Sendable>(
        _ work: @escaping @Sendable () throws(SampleFailure) -> Value
    ) async throws(SampleFailure) -> Value {
        let claimed = isBusy.withLock { busy in
            defer { busy = true }
            return !busy
        }
        guard claimed else { throw .readFailed }

        let handoff = Handoff<Value>()
        let result = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard handoff.wait(with: continuation) else {
                    // Cancelled before the read began: it never runs.
                    isBusy.withLock { $0 = false }
                    return
                }
                queue.async {
                    let result = Result(catching: work)
                    self.isBusy.withLock { $0 = false }
                    handoff.finish(result)
                }
            }
        } onCancel: {
            handoff.cancel()
        }
        return try result.get()
    }

    /// Returns once every read begun so far has finished, including any whose caller stopped waiting. For tests.
    func drained() async {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume() }
        }
    }
}

/// Hands one read's result to the caller waiting for it, or a failure if the caller is cancelled first. Whichever
/// comes first resumes the caller, exactly once; the other is dropped.
private final class Handoff<Value: Sendable>: Sendable {
    private typealias Waiter = CheckedContinuation<Result<Value, SampleFailure>, Never>

    private enum State {
        case starting
        case waiting(Waiter)
        case cancelled
        case done
    }

    private let state = Mutex(State.starting)

    /// Records the waiting caller. Returns false, having already resumed it with a failure, when it was cancelled
    /// before this.
    func wait(with waiter: CheckedContinuation<Result<Value, SampleFailure>, Never>) -> Bool {
        let wasCancelled = state.withLock { state in
            if case .cancelled = state {
                state = .done
                return true
            }
            state = .waiting(waiter)
            return false
        }
        if wasCancelled {
            waiter.resume(returning: .failure(.readFailed))
        }
        return !wasCancelled
    }

    /// The caller's task was cancelled: resume it with a failure now, or as soon as it waits.
    func cancel() {
        resume(with: .failure(.readFailed), otherwise: .cancelled)
    }

    /// The read returned: resume the caller with its result, unless it was resumed already.
    func finish(_ result: Result<Value, SampleFailure>) {
        resume(with: result, otherwise: .done)
    }

    private func resume(with result: Result<Value, SampleFailure>, otherwise next: State) {
        let waiter = state.withLock { state -> Waiter? in
            switch state {
            case let .waiting(waiter):
                state = .done
                return waiter
            case .starting:
                state = next
                return nil
            case .cancelled, .done:
                return nil
            }
        }
        waiter?.resume(returning: result)
    }
}
