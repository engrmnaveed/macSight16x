// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// The source may ignore cancellation. Only its cursor and the request go into that task.
/// Ending a book releases the waiting reader without waiting for the source to come back.
actor LookParts {
    private var ended = false
    private var pending: [UUID: AsyncStream<DayTelling>.Continuation] = [:]

    func end() {
        ended = true
        for reply in pending.values {
            reply.finish()
        }
        pending = [:]
    }

    func read(_ source: DaySource, from position: LedgerPosition?, at moment: Date) async throws -> DayTelling {
        guard !ended, !Task.isCancelled else { throw CancellationError() }
        let id = UUID()
        let (answers, reply) = AsyncStream<DayTelling>.makeStream()
        pending[id] = reply
        let task = Task {
            if let answer = try? await source.tell(from: position, at: moment) {
                reply.yield(answer)
            }
            reply.finish()
        }
        defer {
            pending[id] = nil
            task.cancel()
        }
        for await answer in answers where !ended && !Task.isCancelled {
            return answer
        }
        throw CancellationError()
    }
}
