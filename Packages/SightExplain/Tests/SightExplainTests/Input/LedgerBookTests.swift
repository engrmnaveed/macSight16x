// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import Testing

/// Which telling of a day a ledger is made from, and where a source goes on from.
struct LedgerBookTests {
    @Test(arguments: [
        (nil as Double?, 0.0, false), (-50, 0, false), (0, 0, false), (40, 40, true),
    ])
    func `a day begins at the erase only when that was after midnight`(
        erased: Double?, start: Double, beganAtErase: Bool
    ) {
        let book = LedgerBook(midnight: Clock.start, erased: erased.map(Clock.at), edition: 1)
        #expect(book.start == Clock.at(start) && book.beganAtErase == beganAtErase)
        #expect(book.start == CoveredTime.dayStart(midnight: Clock.start, erased: erased.map(Clock.at)))
    }

    /// What makes what was told before no longer hold makes another book: another day, an erase, and another edition of
    /// the same day.
    @Test func `midnight, an erase and an edition each make another book`() {
        let book = LedgerBook(midnight: Clock.start, erased: nil, edition: 1)
        let others = [
            LedgerBook(midnight: Clock.at(86400), erased: nil, edition: 1),
            LedgerBook(midnight: Clock.start, erased: Clock.at(40), edition: 1),
            LedgerBook(midnight: Clock.start, erased: nil, edition: 2),
        ]
        #expect(Set(others + [book]).count == 4)
        #expect(LedgerBook(midnight: Clock.start, erased: Clock.at(-50), edition: 1) == book)
    }

    /// What a source gives goes on from a position in the same book, or begins a book. It cannot go on from one book
    /// into another.
    @Test func `inputs go on in the book they were asked about, or begin one`() {
        let book = LedgerBook(midnight: Clock.start, erased: nil, edition: 1)
        let begun = LedgerInputs(book: book, mark: 3, inputs: [], coverage: .exact, hasMore: true)
        #expect(begun.follows == nil && begun.position == LedgerPosition(book: book, mark: 3) && begun.hasMore)
        let next = LedgerInputs(after: begun.position, mark: 5, inputs: [], coverage: .sampled)
        #expect(next.follows == begun.position && next.position == LedgerPosition(book: book, mark: 5))
        #expect(!next.hasMore && next.coverage == .sampled)
        // Whose processes a source sees is said by one that is limited to the person's own, and by no other.
        #expect(!begun.isOwnProcessesOnly && !next.isOwnProcessesOnly)
        let own = LedgerInputs(after: next.position, mark: 5, inputs: [], coverage: .sampled, isOwnProcessesOnly: true)
        #expect(own.isOwnProcessesOnly && own.follows == next.position)
    }

    @Test func `printing inputs shows none of them`() throws {
        let record = try Record(Actors.agent(ActorID(), session: SessionID()), Places.host("shown.example")).input
        let book = LedgerBook(midnight: Clock.start, erased: nil, edition: 1)
        let inputs = LedgerInputs(book: book, mark: 1, inputs: [record], coverage: nil)
        #expect("\(inputs)" == "<ledger inputs>" && String(reflecting: inputs) == "<ledger inputs>")
        var dumped = ""
        dump(inputs, to: &dumped)
        #expect(!dumped.contains("shown"))
    }
}
