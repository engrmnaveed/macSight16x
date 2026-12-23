// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
@testable import SightStore
import Synchronization

/// A disk that has as much room as the test says, and counts how often it is asked.
final class MadeRoom: Sendable {
    private let state: Mutex<(free: Int64?, asked: Int)>

    init(free: Int64?) {
        state = Mutex((free, 0))
    }

    var asked: Int {
        state.withLock(\.asked)
    }

    func free(_ bytes: Int64?) {
        state.withLock { $0.free = bytes }
    }

    var room: DiskRoom {
        DiskRoom {
            self.state.withLock { state in
                state.asked += 1
                return state.free
            }
        }
    }
}

/// Rebuilds a database's files as the store does, and notes first how large the log is that the clearing left.
final class LogBeforeRebuild: Sendable {
    private let bytes = Mutex<Int64?>(nil)

    /// Its size at the last rebuild, or `nil` before any.
    var size: Int64? {
        bytes.withLock(\.self)
    }

    func run(_ connection: Database) throws {
        let file = try String.fetchOne(connection, sql: "SELECT file FROM pragma_database_list WHERE name = 'main'")
        let log = try FileManager.default.attributesOfItem(atPath: (file ?? "") + "-wal")
        bytes.withLock { $0 = (log[.size] as? NSNumber)?.int64Value }
        try SightDatabase.rebuild(connection)
    }
}
