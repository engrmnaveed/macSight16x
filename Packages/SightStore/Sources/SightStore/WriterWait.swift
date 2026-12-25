// SPDX-License-Identifier: Apache-2.0

import GRDB
import Synchronization

/// How long one pull waits for the database's writer, all its transactions together. A clearing, the week's deletion
/// or a rebuild of the files can hold the writer for minutes, and what is done after each pull is done every minute all
/// the same (store.md §5).
///
/// A transaction whose turn has not come by then is given up for good: when it comes, nothing is done in it. So a pull
/// never writes after it is over, beside what comes after it. One that has begun runs to its end.
final class WriterWait: Sendable {
    /// Whether a transaction's turn came, or it was given up before that. The first of the two stands.
    private final class Turn: Sendable {
        private let hasCome = Mutex<Bool?>(nil)

        var isGivenUp: Bool {
            hasCome.withLock { $0 == false }
        }

        /// Says that the turn has come, and gives whether the transaction is still wanted.
        func come() -> Bool {
            say(true)
        }

        /// Gives the transaction up, and says whether it is: not where its turn had come.
        func giveUp() -> Bool {
            !say(false)
        }

        private func say(_ word: Bool) -> Bool {
            hasCome.withLock { hasCome in
                let first = hasCome ?? word
                hasCome = first
                return first
            }
        }
    }

    private let clock: any Clock<Duration>
    /// `nil` where the wait has no limit.
    private let left: Mutex<Duration?>

    /// A wait of so long in all, on a clock, or of as long as it takes where the limit is `nil`: one that only a cancel
    /// ends.
    init(_ limit: Duration?, on clock: any Clock<Duration>) {
        self.clock = clock
        left = Mutex(limit)
    }

    /// Writes as `DatabasePool.write(_:)` does, if the writer is free in time. Where it is not, this throws SQLite's
    /// word for a database that something else has. In a cancelled task it waits no longer.
    func write<Value: Sendable>(
        to pool: DatabasePool,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws -> Value {
        try await write(to: pool, by: clock, work)
    }

    private func write<Value: Sendable>(
        to pool: DatabasePool,
        by clock: some Clock<Duration>,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws -> Value {
        let turn = Turn()
        let asked = clock.now
        let (ends, end) = AsyncStream<Void>.makeStream()
        let writing = Task {
            defer { end.finish() }
            return try await pool.write { [self] connection in
                guard turn.come() else { throw DatabaseError(resultCode: .SQLITE_BUSY) }
                left.withLock { left in left = left.map { $0 - asked.duration(to: clock.now) } }
                return try work(connection)
            }
        }
        let limited = left.withLock(\.self).map { limit in
            Task {
                guard await (try? clock.sleep(for: limit)) != nil, turn.giveUp() else { return }
                end.finish()
            }
        }
        defer { limited?.cancel() }
        // Until it is written, the time is up, or this task is cancelled.
        for await _ in ends {}
        if Task.isCancelled {
            writing.cancel()
            guard !turn.giveUp() else { throw CancellationError() }
        } else if turn.isGivenUp {
            throw DatabaseError(resultCode: .SQLITE_BUSY)
        }
        return try await writing.value
    }
}

extension DatabasePool {
    /// Writes, and waits for the writer for as long as a wait allows, or as long as it takes where there is none.
    func write<Value: Sendable>(
        within wait: WriterWait?,
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws -> Value {
        guard let wait else { return try await write(work) }
        return try await wait.write(to: self, work)
    }
}
