// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Synchronization

/// Keeps work on a database's connection where it is until the test lets it go. After a minute it lets go by itself,
/// so that a test in which something waits for it by mistake fails and does not hang.
final class Hold: Sendable {
    private struct State {
        var begun = 0
        var isInside = false
        var isHeld = true
    }

    private let state = Mutex(State())

    /// How often something came to it.
    var begun: Int {
        state.withLock(\.begun)
    }

    /// Whether something is held now.
    var isInside: Bool {
        state.withLock(\.isInside)
    }

    func letGo() {
        state.withLock { $0.isHeld = false }
    }

    /// Waits to be let go of. It runs a statement now and then, so that what cancels the task it runs in ends it.
    func wait(_ connection: Database) throws {
        state.withLock { state in
            state.begun += 1
            state.isInside = true
        }
        defer { state.withLock { $0.isInside = false } }
        let deadline = ContinuousClock.now + .seconds(60)
        while state.withLock(\.isHeld), ContinuousClock.now < deadline {
            try connection.execute(sql: "SELECT 1")
            Thread.sleep(forTimeInterval: 0.001)
        }
    }

    /// Rebuilds a database's files as the store does, once it is let go.
    func rebuild(_ connection: Database) throws {
        try wait(connection)
        try SightDatabase.rebuild(connection)
    }

    /// Reads from the state the database is in now for as long as it is held.
    func read(_ database: SightDatabase) async throws {
        try await database.pool.read { connection in
            // The first statement takes the snapshot.
            _ = try Int.fetchOne(connection, sql: "SELECT count(*) FROM flow")
            try self.wait(connection)
        }
    }
}
