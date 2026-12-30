// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows

/// How many rows a clearing changes, at the most.
struct FlowClearingExtent: Equatable {
    /// Connections with a far end.
    var connections: Int64 = 0
    /// Contacts that go or are made again.
    var contacts: Int64 = 0
    /// Rows of minutes and of hours that say where.
    var minutes: Int64 = 0
    var hours: Int64 = 0

    var isNothing: Bool {
        self == Self()
    }

    /// That of two clearings which are made in one transaction, and change no row twice.
    static func + (one: Self, other: Self) -> Self {
        Self(
            connections: one.connections + other.connections, contacts: one.contacts + other.contacts,
            minutes: one.minutes + other.minutes, hours: one.hours + other.hours
        )
    }

    /// The pages these change, were no two of them on one page:
    /// - of a connection its own, and one where it was and one where it goes in each of the two indexes it moves in;
    /// - of a contact its two, the place's two, and three of each of the two connections whose first contact can
    ///   change with it;
    /// - of a minute three where it was, three where it goes, and the place's two;
    /// - of an hour two and two.
    var pages: Int64 {
        let parts: [(rows: Int64, each: Int64)] = [(connections, 5), (contacts, 10), (minutes, 8), (hours, 4)]
        return parts.reduce(0) { sum, part in
            let (pages, isOver) = part.rows.multipliedReportingOverflow(by: part.each)
            let (next, isSumOver) = sum.addingReportingOverflow(pages)
            return isOver || isSumOver ? .max : next
        }
    }
}

/// A clearing is one transaction, and until it is written back the log holds every page it changed, each once. That is
/// what it needs beside the file, which itself hardly grows.
extension DiskRoom {
    /// How many bytes must be free to clear some rows of a database: never more than for all of it.
    static func neededToClear(_ extent: FlowClearingExtent, pages: Int64, pageSize: Int64) -> Int64 {
        min(extent.pages, pages) * (pageSize + headerOfPage) + spare
    }

    /// Refuses a clearing for which there is too little room, before it changes anything. Where nothing says how much
    /// there is, it is tried: one that then fails leaves nothing.
    func checkToClear(_ extent: FlowClearingExtent, _ connection: Database) throws {
        guard !extent.isNothing, let free = free() else { return }
        let pages = try Int64.fetchOne(connection, sql: StoreSQL.pageCount) ?? 0
        let pageSize = try Int64.fetchOne(connection, sql: StoreSQL.pageSize) ?? 0
        let needed = Self.neededToClear(extent, pages: pages, pageSize: pageSize)
        guard free >= needed else { throw NoRoom(needed: needed) }
    }
}

extension FlowClearingFailure {
    /// Why a clearing failed.
    init(_ error: any Error) {
        self = if let noRoom = error as? NoRoom {
            .noRoom(needed: noRoom.needed)
        } else if SightDatabase.resultCode(error) == ResultCode.SQLITE_FULL.rawValue {
            .noRoom(needed: nil)
        } else {
            .databaseFailed
        }
    }
}
