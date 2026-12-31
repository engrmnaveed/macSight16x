// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain

/// The source may ignore cancellation. Only its cursor and the request go into that task.
/// Ending a book releases the waiting reader without waiting for the source to come back.
actor LookParts {
    let id = UUID()
    private var ended: Task<Void, Never>?
    private var pending: [UUID: () -> Void] = [:]

    private let forget: @Sendable (UUID) async -> Void

    init(forget: @escaping @Sendable (UUID) async -> Void) {
        self.forget = forget
    }

    func end(budget: LookBudget) async {
        if ended == nil {
            for cancel in pending.values {
                cancel()
            }
            pending = [:]
            ended = Task {
                await forget(id)
                budget.release(self)
            }
        }
        await ended?.value
    }

    func read(_ source: DaySource, from position: LedgerPosition?, at moment: Date) async throws -> DayTelling {
        guard ended == nil, !Task.isCancelled else { throw CancellationError() }
        let id = UUID()
        let (answers, reply) = AsyncStream<DayTelling>.makeStream()
        let task = Task {
            if let answer = try? await source.tell(from: position, at: moment) {
                reply.yield(answer)
            }
            reply.finish()
        }
        pending[id] = {
            task.cancel()
            reply.finish()
        }
        defer {
            pending[id] = nil
            task.cancel()
        }
        return try await withTaskCancellationHandler {
            for await answer in answers where ended == nil && !Task.isCancelled {
                return answer
            }
            throw CancellationError()
        } onCancel: {
            task.cancel()
        }
    }
}
