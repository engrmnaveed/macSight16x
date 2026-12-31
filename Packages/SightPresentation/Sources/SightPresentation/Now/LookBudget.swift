// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Synchronization

/// One allowance for the extra book, including dropped reads and reads in a later window.
/// Work is cumulative. Space is charged for the book in hand and both saved source positions.
final class LookBudget: Sendable {
    /// 10 seconds, 80,000 inputs and 24 MiB leave room over the ordinary ten-hour trial
    /// (0.33 seconds, 54,014 inputs and 18.3 MiB reserved, rounded up).
    static let timeLimit = Duration.seconds(10)
    static let inputLimit = 80000
    static let byteLimit = 24 * 1024 * 1024

    struct Used {
        var time = Duration.zero
        var inputs = 0
        var bytes = 0
        var source = 0
        var stopped = false
        var running = false

        var exhausted: Bool {
            stopped || time >= timeLimit || inputs >= inputLimit || bytes + source >= byteLimit
        }
    }

    private let used = Mutex(Used())
    var exhausted: Bool {
        used.withLock { $0.exhausted }
    }

    var measured: Used {
        used.withLock { $0 }
    }

    func use(_ time: Duration) {
        used.withLock { $0.time += time }
    }

    func take(inputs: Int, source: Int = 0) -> Bool {
        used.withLock {
            guard !$0.exhausted else { return false }
            $0.inputs += inputs
            $0.source = source
            $0.stopped = $0.exhausted
            return !$0.stopped
        }
    }

    /// Replace the estimate as groups close or a book starts over. A limit already reached stays reached.
    func keep(bytes: Int) -> Bool {
        used.withLock {
            guard !$0.exhausted else { return false }
            $0.bytes = bytes
            $0.stopped = $0.exhausted
            return !$0.stopped
        }
    }

    /// The page's own deadline can expire first, while this read waits for a source.
    func stopIfRunning() -> Bool {
        used.withLock {
            if $0.running {
                $0.stopped = true
            }
            return $0.stopped
        }
    }

    /// End the wait even when a source ignores cancellation. A late answer cannot enter the keeper.
    func read<Value: Sendable>(
        _ work: @escaping @Sendable () async -> Value
    ) async -> Value? {
        let start = ContinuousClock.now
        let left = used.withLock {
            $0.running = true
            return Self.timeLimit - $0.time
        }
        defer {
            use(ContinuousClock.now - start)
            used.withLock { $0.running = false }
        }
        guard !exhausted else { return nil }
        let (answers, reply) = AsyncStream<Value>.makeStream()
        let task = Task {
            await reply.yield(work())
            reply.finish()
        }
        let limit = Task {
            try? await Task.sleep(until: start + left, clock: .continuous)
            guard !Task.isCancelled else { return }
            reply.finish()
        }
        defer {
            task.cancel()
            limit.cancel()
        }
        for await answer in answers {
            return answer
        }
        return nil
    }
}

extension DaySource {
    /// Reading up to the look costs time. Only inputs for the new interval count towards its work.
    func limited(by budget: LookBudget, after look: Date, parts: LookParts) -> DaySource {
        DaySource(coverage: coverage, tell: { position, moment in
            guard !budget.exhausted else { throw CancellationError() }
            let told = try await parts.read(self, from: position, at: moment)
            let count = told.inputs.inputs.count { input in
                switch input {
                case let .connection(record): record.firstSeen > look
                case let .gap(gap): gap.to > look
                case let .lookedOnly(stretch): stretch.to.map { $0 > look } ?? true
                case let .watermark(mark):
                    if case let .known(through) = mark.observedThrough(.connections) {
                        through > look
                    } else {
                        true
                    }
                }
            }
            guard await budget.take(inputs: count, source: stored?.retainedBytes ?? 0) else {
                throw CancellationError()
            }
            return told
        }, state: state).sharing(browsers)
    }
}
