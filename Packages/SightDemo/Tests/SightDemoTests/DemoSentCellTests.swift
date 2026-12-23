// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightExplain
import Testing

/// The Sent and Received cells of every row of the sample day: each is the plain count of its bytes, but for the one
/// upload that was held, which says how much was kept back once its hold is over (views.md §13.7).
struct DemoSentCellTests {
    /// The rows at a moment, as the 4× table gets them.
    static func rows(at moment: Date) throws -> [ConnectionRow] {
        try BurstGrouper.group(Activity.make().inputs(through: moment)).compactMap {
            ConnectionRow($0, session: nil, context: Activity.context)
        }
    }

    /// What a cell's own number reads as, with nothing said of a hold.
    static func plain(_ cell: AmountCell) throws -> String {
        let size = try cell.bytes.map { try Day.formatter.byteSize(#require(Int64(exactly: $0))) }
        switch cell.kind {
        case .exact: return try #require(size)
        case .atLeast: return try "At least \(#require(size))"
        case .notKnownYet: return "Not known yet"
        case .notKnown: return "Not known"
        }
    }

    /// The row of the held upload.
    static func held(_ rows: [ConnectionRow]) throws -> ConnectionRow {
        let held = rows.filter { $0.destination.detail?.reading(.styled).text == SampleDayReview.held }
        return try #require(held.count == 1 ? held.first : nil, "\(held.count) rows of the held upload")
    }

    /// Right after the person kept the upload stopped, and at the day's now.
    @Test(arguments: [Day.at(9, 40, 31), Day.at(9, 41), Day.now])
    func `one cell of the day says what was kept back, and every other is its count`(moment: Date) throws {
        let rows = try Self.rows(at: moment)
        #expect(rows.count > 10, "\(rows.count) rows")
        let others = try rows.filter { try $0.sent.text != Self.plain($0.sent) }
        let held = try Self.held(rows)
        #expect(others == [held])
        #expect(held.sent.text == "0 of 1.2 MB")
        #expect(held.sent.kind == .exact && held.sent.bytes == 0)
        #expect(held.received.text == "0 bytes")
        #expect(held.verdict == .stoppedByYou)
        for row in rows {
            #expect(try row.received.text == Self.plain(row.received))
        }
    }

    /// While the hold waits its connection is open, so what it sent is still to come and nothing says it is none.
    @Test func `while the upload waits its cell is not known yet`() throws {
        let rows = try Self.rows(at: DemoHoldTests.asked)
        let held = try Self.held(rows)
        #expect(held.verdict == .held)
        #expect(held.sent.text == "Not known yet" && held.received.text == "Not known yet")
        for row in rows {
            #expect(try row.sent.text == Self.plain(row.sent))
        }
    }

    @Test func `before the upload was held every cell is its count`() throws {
        for row in try Self.rows(at: Day.at(9, 39)) {
            #expect(try row.sent.text == Self.plain(row.sent))
        }
    }
}
