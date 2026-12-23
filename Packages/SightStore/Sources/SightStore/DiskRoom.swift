// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB

/// How much room the disk has, asked before the store begins something large: what cannot finish is not begun, since it
/// would fill the disk for every other app before it failed (store.md §15.8).
struct DiskRoom: Sendable {
    /// How many bytes are free, or `nil` when that is not known.
    let free: @Sendable () -> Int64?

    /// What is left free beside what is needed.
    static let spare: Int64 = 16 << 20

    /// A page in the log has a header of its own.
    static let headerOfPage: Int64 = 24

    /// How many bytes must be free to rebuild a file with so many pages in use: a copy of them all, and the log that
    /// the copy is written back through.
    static func neededToRebuild(pages: Int64, pageSize: Int64) -> Int64 {
        pages * (2 * pageSize + headerOfPage) + spare
    }

    /// Refuses to rebuild a database's file where there is too little room for it. Where nothing says how much there
    /// is, it is tried.
    func checkForRebuild(_ connection: Database) throws {
        guard let free = free() else { return }
        let pages = try Int64.fetchOne(connection, sql: StoreSQL.pageCount) ?? 0
        let unused = try Int64.fetchOne(connection, sql: StoreSQL.freePages) ?? 0
        let pageSize = try Int64.fetchOne(connection, sql: StoreSQL.pageSize) ?? 0
        let needed = Self.neededToRebuild(pages: pages - unused, pageSize: pageSize)
        guard free >= needed else { throw NoRoom(needed: needed) }
    }
}

extension DiskRoom {
    /// The room on the volume of a file, with what macOS frees there by itself when it is needed. Where a volume does
    /// not say that, what is free now.
    init(at url: URL) {
        free = {
            // Asked of a new value each time: one keeps what it was told.
            let folder = URL(filePath: url.deletingLastPathComponent().path(percentEncoded: false))
            let values = try? folder.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            ])
            if let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 {
                return free
            }
            return values?.volumeAvailableCapacity.map(Int64.init)
        }
    }
}

/// There is too little room for something, which was not begun.
struct NoRoom: Error, Equatable {
    /// How many bytes must be free for it.
    let needed: Int64
}
