// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Synchronization

/// One allowance for the extra book, including dropped reads and reads in a later window.
/// Work is cumulative. Space is charged for the book in hand and both saved source positions.
final class LookBudget: Sendable {
    struct Used {
        var time = Duration.zero
        var inputs = 0
        var bytes = 0
        var source = 0
        var stopped = false
        var running = false

        var exhausted: Bool {
            stopped || time >= .seconds(10) || inputs >= 2000 || bytes + source >= 2 * 1024 * 1024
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

    func take(inputs: Int, bytes: Int, source: Int = 0, startsBook: Bool = false) -> Bool {
        used.withLock {
            guard !$0.exhausted else { return false }
            $0.inputs += inputs
            $0.bytes = (startsBook ? 0 : $0.bytes) + bytes
            $0.source = source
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
            return Duration.seconds(10) - $0.time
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
    /// Reserve for the grouper, closed bursts, their runs, row identities and both readings.
    /// A record before the look contributes coverage and browser membership only.
    func limited(by budget: LookBudget, after look: Date) -> DaySource {
        DaySource(coverage: coverage, tell: { position, moment in
            guard !budget.exhausted else { throw CancellationError() }
            let told = try await tell(from: position, at: moment)
            let inputs = told.inputs.inputs
            var connections: Set<UUID> = []
            var bytes = told.begun.count * 1024 + told.sessions.browsers.count * 64
            for input in inputs.prefix(2000) {
                switch input {
                case let .connection(record):
                    guard record.firstSeen > look else {
                        bytes += 128
                        continue
                    }
                    bytes += connections.insert(record.id.rawValue).inserted ? 6144 : 128
                    if case let .observed(name) = record.subject.name {
                        bytes += name.untrusted.utf8.count * 4
                    }
                    if case let .named(tool) = record.tool {
                        bytes += tool.untrusted.utf8.count * 4
                    }
                case .gap, .lookedOnly: bytes += 1024
                case .watermark: break
                }
            }
            guard await budget.take(
                inputs: inputs.count, bytes: bytes, source: stored?.retainedBytes ?? 0,
                startsBook: told.inputs.follows == nil
            ) else { throw CancellationError() }
            return told
        }, state: state)
    }
}
