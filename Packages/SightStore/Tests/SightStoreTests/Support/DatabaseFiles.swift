// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import Synchronization

/// A database's three files read as bytes: the file itself, its log, and the memory its connections share.
enum DatabaseFiles {
    /// How often any of some values stands in any of the three.
    static func copies(of values: [Data], at url: URL) throws -> Int {
        let path = url.path(percentEncoded: false)
        return try [path, path + "-wal", path + "-shm"].reduce(0) { total, file in
            guard FileManager.default.fileExists(atPath: file) else { return total }
            let bytes = try Data(contentsOf: URL(filePath: file))
            return values.reduce(total) { $0 + count(of: $1, in: bytes) }
        }
    }

    private static func count(of value: Data, in bytes: Data) -> Int {
        var copies = 0
        var from = bytes.startIndex
        while let found = bytes.range(of: value, in: from ..< bytes.endIndex) {
            copies += 1
            from = found.upperBound
        }
        return copies
    }
}

extension DatabasePool {
    /// Does some work the first time the writer's connection begins a statement that starts so. The statement waits for
    /// it. The work must not use this connection.
    func whenWriterBegins(_ statement: String, _ work: @escaping @Sendable () -> Void) async throws {
        let isDone = Mutex(false)
        try await writeWithoutTransaction { connection in
            connection.trace { event in
                guard case let .statement(begun) = event, begun.sql.hasPrefix(statement) else { return }
                let isFirst = isDone.withLock { isDone in
                    defer { isDone = true }
                    return !isDone
                }
                if isFirst {
                    work()
                }
            }
        }
    }
}
