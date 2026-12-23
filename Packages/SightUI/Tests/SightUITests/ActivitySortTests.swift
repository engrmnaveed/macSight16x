// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The 4× table's orders (views.md §13.10): the newest first by default; each sortable column both ways; amounts by
/// their bytes with the not-known ones last in both directions; verdicts by strictness; ties by time, the newest first;
/// and the gaps placed by time, or first under any other column.
struct ActivitySortTests {
    static let now = ActivitySamples.now

    /// A row with only what an order reads.
    static func row(
        _ id: UInt64,
        secondsAgo: TimeInterval,
        who: String = "Zed",
        destination: String = "GitHub",
        host: String? = nil,
        sent: UInt64? = nil,
        received: UInt64? = nil,
        verdict: ActivityTableRow.Verdict = .inScope
    ) -> ActivityTableRow {
        func amount(_ bytes: UInt64?) -> ActivityAmount {
            bytes.map { ActivityAmount(kind: .exact, text: "\($0) bytes", bytes: $0) }
                ?? ActivityAmount(kind: .notKnown, text: "Not known", bytes: nil)
        }
        func cell(_ text: String, _ style: ActivityCellText.Style = .body) -> ActivityCellText {
            ActivityCellText(text: text, names: [0 ..< text.unicodeScalars.count], spoken: text, style: style)
        }
        return ActivityTableRow(
            id: .init(id), actor: .agent, time: now.addingTimeInterval(-secondsAgo), notice: nil,
            who: cell(who), what: cell("Talked to it"), destination: cell(destination),
            destinationDetail: host.map { cell($0, .dataSmall) }, sent: amount(sent), received: amount(received),
            verdict: verdict, verdictText: "\(verdict)", detail: ActivityTableSamples.rows[0].detail
        )
    }

    static func ids(_ rows: [ActivityTableRow]) -> [UInt64] {
        rows.map(\.id.rawValue)
    }

    /// Rows as the feed gives them: the newest first.
    static func newestFirst(_ rows: [ActivityTableRow]) -> [ActivityTableRow] {
        rows.sorted { ($0.time, $0.id) > ($1.time, $1.id) }
    }

    @Test func `the newest first by default, and the oldest first the other way`() {
        let rows = Self.newestFirst([
            Self.row(1, secondsAgo: 300), Self.row(2, secondsAgo: 60), Self.row(3, secondsAgo: 120),
        ])
        #expect(Self.ids(ActivitySort.newestFirst.sorted(rows)) == [2, 3, 1])
        #expect(Self.ids(ActivitySort(column: .time, isAscending: true).sorted(rows)) == [1, 3, 2])
        #expect(ActivitySort.newestFirst == ActivitySort(column: .time, isAscending: false))
    }

    @Test func `names in the person's order of text, both ways, ties by time`() {
        let rows = Self.newestFirst([
            Self.row(1, secondsAgo: 10, who: "cursor"), Self.row(2, secondsAgo: 20, who: "Claude Code"),
            Self.row(3, secondsAgo: 30, who: "Codex"), Self.row(4, secondsAgo: 5, who: "Codex"),
            Self.row(5, secondsAgo: 40, who: "Agent 10"), Self.row(6, secondsAgo: 50, who: "Agent 9"),
        ])
        let actor = ActivitySort(column: .actor, isAscending: true)
        #expect(Self.ids(actor.sorted(rows)) == [6, 5, 2, 4, 3, 1], "numbers in names in order, case set aside")
        #expect(Self.ids(actor.choosing(.actor).sorted(rows)) == [1, 4, 3, 2, 5, 6], "Z to A, a tie still newest first")
    }

    @Test func `the destination by its title, then by what is beneath it`() {
        let rows = Self.newestFirst([
            Self.row(1, secondsAgo: 10, destination: "Not recognized", host: "b.example"),
            Self.row(2, secondsAgo: 20, destination: "GitHub", host: "github.com"),
            Self.row(3, secondsAgo: 30, destination: "Not recognized", host: "a.example"),
            Self.row(4, secondsAgo: 40, destination: "Anthropic"),
        ])
        let order = ActivitySort(column: .destination, isAscending: true)
        #expect(Self.ids(order.sorted(rows)) == [4, 2, 3, 1])
        #expect(Self.ids(order.choosing(.destination).sorted(rows)) == [1, 3, 2, 4])
    }

    /// Amounts by their bytes, never their words; an amount not known is last whichever way the column runs.
    @Test(arguments: [ActivitySort.Column.sent, .received])
    func `amounts by bytes, the not-known ones last both ways`(column: ActivitySort.Column) {
        func row(_ id: UInt64, _ secondsAgo: TimeInterval, _ bytes: UInt64?) -> ActivityTableRow {
            column == .sent
                ? Self.row(id, secondsAgo: secondsAgo, sent: bytes)
                : Self.row(id, secondsAgo: secondsAgo, received: bytes)
        }
        let rows = Self.newestFirst([
            row(1, 10, nil), row(2, 20, 2_100_000), row(3, 30, 0), row(4, 40, 38000), row(5, 50, nil),
            row(6, 60, 38000),
        ])
        let largest = ActivitySort.newestFirst.choosing(column)
        #expect(!largest.isAscending, "the largest first when chosen")
        #expect(Self.ids(largest.sorted(rows)) == [2, 4, 6, 3, 1, 5])
        #expect(Self.ids(largest.choosing(column).sorted(rows)) == [3, 4, 6, 2, 1, 5])
    }

    /// "0 of 1.2 MB" is nothing sent, whatever the words say was kept back: the held row sorts with the zeros, under a
    /// row that sent one byte and above those not known.
    @Test func `a held upload sorts by what was sent, not by what was kept back`() throws {
        let held = try #require(ActivityTableSamples.rows.first { $0.sent.text == "0 of 1.2 MB" })
        let rows = Self.newestFirst([
            held, Self.row(1, secondsAgo: 10, sent: 0), Self.row(2, secondsAgo: 20, sent: 1),
            Self.row(3, secondsAgo: 5000, sent: 0), Self.row(4, secondsAgo: 30), Self.row(5, secondsAgo: 40, sent: 2),
        ])
        let largest = ActivitySort(column: .sent, isAscending: false)
        #expect(Self.ids(largest.sorted(rows)) == [5, 2, 1, held.id.rawValue, 3, 4])
        #expect(Self.ids(largest.choosing(.sent).sorted(rows)) == [1, held.id.rawValue, 3, 2, 5, 4])
    }

    /// Verdicts by strictness: a stop, a hold, a note, then the passes, "Seen only" and "Not a connection"; verdicts of
    /// one strictness by time.
    @Test func `verdicts by strictness, ties by time`() {
        let verdicts: [ActivityTableRow.Verdict] = [
            .inScope, .stoppedByYou, .notDecided, .held, .allowed, .new, .notAConnection, .stopped, .noted,
            .heldAnswerNotKnown,
        ]
        let rows = Self.newestFirst(verdicts.enumerated().map { index, verdict in
            Self.row(UInt64(index), secondsAgo: Double(index) * 10, verdict: verdict)
        })
        let strictest = ActivitySort.newestFirst.choosing(.verdict)
        #expect(strictest.sorted(rows).map(\.verdict) == [
            .stoppedByYou, .stopped, .held, .heldAnswerNotKnown, .new, .noted, .inScope, .allowed, .notDecided,
            .notAConnection,
        ])
        #expect(strictest.choosing(.verdict).sorted(rows).map(\.verdict) == [
            .notAConnection, .notDecided, .allowed, .inScope, .new, .noted, .held, .heldAnswerNotKnown,
            .stoppedByYou, .stopped,
        ], "the least strict first, a tie still the newest first")
        #expect(Set(ActivityTableRow.Verdict.allCases.map(\.strictness)).count == 7)
    }

    /// Choosing a header: the other way on the same column, a new column its own way.
    @Test func `choosing a header`() {
        let order = ActivitySort.newestFirst
        #expect(order.choosing(.time) == ActivitySort(column: .time, isAscending: true))
        #expect(order.choosing(.actor) == ActivitySort(column: .actor, isAscending: true))
        #expect(order.choosing(.destination) == ActivitySort(column: .destination, isAscending: true))
        for column in [ActivitySort.Column.sent, .received, .verdict] {
            #expect(order.choosing(column) == ActivitySort(column: column, isAscending: false), "\(column)")
        }
        #expect(order.choosing(.sent).choosing(.sent) == ActivitySort(column: .sent, isAscending: true))
    }

    /// While Sent and Received are out of a narrow table, an order by one of them stands aside for the newest first,
    /// and returns with the columns; the choice itself is kept (the lead's ruling F2).
    @Test func `an order by a column not shown gives way to the newest first`() {
        for column in [ActivitySort.Column.sent, .received] {
            for isAscending in [false, true] {
                let chosen = ActivitySort(column: column, isAscending: isAscending)
                #expect(chosen.inForce(showsAmounts: false) == .newestFirst, "\(column)")
                #expect(chosen.inForce(showsAmounts: true) == chosen, "\(column)")
            }
        }
        for column in [ActivitySort.Column.time, .actor, .destination, .verdict] {
            let chosen = ActivitySort(column: column, isAscending: true)
            #expect(chosen.inForce(showsAmounts: false) == chosen, "\(column)")
        }
        let rows = Self.newestFirst([
            Self.row(1, secondsAgo: 10, sent: 5), Self.row(2, secondsAgo: 20, sent: 50), Self.row(3, secondsAgo: 30),
        ])
        let bySent = ActivitySort(column: .sent, isAscending: false)
        #expect(Self.ids(bySent.inForce(showsAmounts: false).sorted(rows)) == [1, 2, 3])
        #expect(Self.ids(bySent.inForce(showsAmounts: true).sorted(rows)) == [2, 1, 3])
    }

    /// A header chosen again reverses the order the person sees (the review's U07): from the order drawn, so while an
    /// order by Sent stands aside, choosing Time gives the oldest first.
    @Test func `choosing the same header again reverses the order`() {
        var order = ActivitySort.newestFirst
        for column in ActivitySort.Column.allCases {
            order = ActivityTableHeader.choosing(column, from: order, showsAmounts: true)
            let again = ActivityTableHeader.choosing(column, from: order, showsAmounts: true)
            #expect(again.column == column && again.isAscending == !order.isAscending, "\(column)")
            // Rows that differ in time and in Sent alone: by those two columns the order reverses whole.
            if column == .time || column == .sent {
                let rows = Self.newestFirst((1 ... 4).map { Self.row($0, secondsAgo: Double($0) * 60, sent: $0 * 10) })
                #expect(Self.ids(again.sorted(rows)) == Self.ids(order.sorted(rows)).reversed(), "\(column)")
            }
        }
        let bySent = ActivitySort(column: .sent, isAscending: false)
        #expect(ActivityTableHeader.choosing(.time, from: bySent, showsAmounts: false)
            == ActivitySort(column: .time, isAscending: true))
        #expect(ActivityTableHeader.choosing(.time, from: bySent, showsAmounts: true) == .newestFirst)
    }

    /// A gap stands at its time while the table is sorted by time, a row of one time before it when the newest come
    /// first; under any other column the gaps come first; every chip shows them.
    @Test func `the gaps by time, or first under another column`() throws {
        let timeline = ActivityTableSamples.timeline
        let gap = try #require(timeline.gaps.first)
        let newest = timeline.tableEntries(.all, sort: .newestFirst)
        let place = try #require(newest.firstIndex { $0.isGap })
        #expect(newest[..<place].allSatisfy { ($0.row?.time ?? .distantFuture) >= gap.time })
        #expect(newest[(place + 1)...].allSatisfy { ($0.row?.time ?? .distantPast) < gap.time })
        let oldest = timeline.tableEntries(.all, sort: ActivitySort(column: .time, isAscending: true))
        #expect(oldest.map(\.id) == newest.map(\.id).reversed())
        for column in [ActivitySort.Column.actor, .destination, .sent, .received, .verdict] {
            let entries = timeline.tableEntries(.all, sort: ActivitySort(column: column, isAscending: true))
            #expect(entries.first?.isGap == true, "\(column)")
            #expect(entries.count(where: \.isGap) == timeline.gaps.count)
        }
        for filter in ActivityFilter.allCases {
            #expect(timeline.tableEntries(filter, sort: .newestFirst).count(where: \.isGap) == timeline.gaps.count)
        }
        let new = timeline.tableEntries(.new, sort: .newestFirst).compactMap(\.row)
        #expect(!new.isEmpty && new.allSatisfy { $0.notice == .new })
    }
}
