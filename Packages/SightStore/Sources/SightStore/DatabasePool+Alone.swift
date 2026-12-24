// SPDX-License-Identifier: Apache-2.0

import Dispatch
import GRDB
import SightCore

extension DatabasePool {
    /// Runs short work on the writer's connection while no read of this database is under way. A read asked for
    /// meanwhile waits until it is over (store.md §6).
    ///
    /// GRDB's own `async` barrier begins on a concurrent queue, and macOS gave such a queue no thread while the shared
    /// pool was full of tasks at the priority of what a person waits for, however often they gave way. Tasks of a lower
    /// priority did not hold it back. Every read asked for after it would stand behind it for as long. A serial queue
    /// did get one, and the synchronous barrier runs on the thread that calls it. The queue is made for the one call,
    /// so nothing else can ever wait in it.
    ///
    /// In a cancelled task it is refused. Once it was called for, a cancel does not stop it, so nothing that takes long
    /// belongs here: a rebuild goes through `writeWithoutTransaction`.
    func alone<Value: Sendable>(
        _ work: @escaping @Sendable (Database) throws -> Value
    ) async throws -> Value {
        try Task.checkCancellation()
        let queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".store.alone", qos: .userInitiated)
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                continuation.resume(with: Result { try self.barrierWriteWithoutTransaction(work) })
            }
        }
    }
}
