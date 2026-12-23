// SPDX-License-Identifier: Apache-2.0

import GRDB
@testable import SightStore
import Synchronization

/// Rebuilds a database's files as the store does and counts it, or fails as it is told to. Given other work on the
/// files, it does that instead.
final class Rebuilds: Sendable {
    private let state = Mutex<(runs: Int, failure: ResultCode?)>((0, nil))
    private let work: SightDatabase.Rebuild

    init(by work: @escaping SightDatabase.Rebuild = SightDatabase.rebuild) {
        self.work = work
    }

    var runs: Int {
        state.withLock(\.runs)
    }

    func fail(_ code: ResultCode?) {
        state.withLock { $0.failure = code }
    }

    func run(_ connection: Database) throws -> Bool {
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
