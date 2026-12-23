// SPDX-License-Identifier: Apache-2.0

/// What comes of a task, or `nil` when the test that waits for it is cancelled first, as its time limit does.
///
/// `Task.value` does not answer cancellation, so a test does not wait on it alone: the task may be the very thing that
/// hangs, and then the run would not end either.
func result<Success: Sendable, Failure>(of task: Task<Success, Failure>) async -> Result<Success, Failure>? {
    let (results, continuation) = AsyncStream.makeStream(of: Result<Success, Failure>.self)
    Task {
        await continuation.yield(task.result)
        continuation.finish()
    }
    return await results.first { _ in true }
}
