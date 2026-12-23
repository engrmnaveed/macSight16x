// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore
import Synchronization

/// Rebuilds a database's files as the store does and counts it, or fails as it is told to. Given other work on the
/// files, it does that instead, and gives back what that does.
final class Rebuilds<Outcome>: Sendable {
    private let state = Mutex<(runs: Int, failure: ResultCode?)>((0, nil))
    private let work: @Sendable (Database) throws -> Outcome

    init(by work: @escaping @Sendable (Database) throws -> Outcome) {
        self.work = work
    }

    convenience init() where Outcome == Void {
        self.init(by: SightDatabase.rebuild)
    }

    var runs: Int {
        state.withLock(\.runs)
    }

    func fail(_ code: ResultCode?) {
        state.withLock { $0.failure = code }
    }

    func run(_ connection: Database) throws -> Outcome {
        let failure = state.withLock { state in
            state.runs += 1
            return state.failure
        }
        if let failure {
            throw DatabaseError(resultCode: failure)
        }
        return try work(connection)
    }
}
