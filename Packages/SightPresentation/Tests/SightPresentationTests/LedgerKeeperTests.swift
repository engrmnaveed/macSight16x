// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// How the day's ledger is kept from read to read (views.md §15.4): each input counted once, whatever is dropped,
/// given in parts or told again; and which rows are worded, and when again. `NetworkDayPageTests` holds what page a day
/// becomes.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct LedgerKeeperTests {
    /// A read, or a failed test when there was nothing to give.
    static func read(
        _ keeper: LedgerKeeper, at moment: Date = NetworkDay.now
    ) async throws -> LedgerKeeper.Read {
        try #require(await keeper.read(at: moment))
    }

    // MARK: Each input once

    /// GitHub's one connection moved 1 KB. Read again and again with nothing new it is still 1 KB, and with one more
    /// connection it is 2 KB.
    @Test func `a read asks only for what came since, and counts it once`() async throws {
        let (first, second) = try (NetworkDay.connection(after: 60), NetworkDay.connection(after: 120))
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [first]) },
            { .onward($0, mark: 1, []) },
            { .onward($0, mark: 2, [second]) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        let amounts = try await [
            NetworkDay.amount("GitHub", in: Self.read(keeper).page),
            NetworkDay.amount("GitHub", in: Self.read(keeper).page),
            NetworkDay.amount("GitHub", in: Self.read(keeper).page),
        ]
        #expect(amounts == ["1.0 KB", "1.0 KB", "2.0 KB"])
        #expect(source.marks == [nil, 1, 1])
    }

    /// Minute by minute through the sample day, the rows are those of the day read at once, at every step.
    @Test func `the sample day read as it goes is the day read at once`() async throws {
        let network = try NetworkDay.network()
        let keeper = NetworkDay.keeper { network.inputs(after: $0, at: $1) }
        for moment in [
            NetworkDay.at(3, 10), NetworkDay.at(3, 30), NetworkDay.at(8, 40), NetworkDay.at(9, 39, 58),
            NetworkDay.at(9, 40, 20), NetworkDay.at(9, 41), NetworkDay.now,
        ] {
            let read = try #require(await keeper.read(at: moment, isOpen: true))
            let whole = try await NetworkDay.page(at: moment, isOpen: true)
            #expect(try NetworkDay.rows(read.page).map(NetworkDay.cells) == NetworkDay.rows(whole)
                .map(NetworkDay.cells))
        }
    }

    // MARK: A day in parts

    @Test func `a day that comes in parts is read to its end before there is a page`() async throws {
        let parts = try [60, 120, 180].map { try NetworkDay.connection(after: $0) }
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [parts[0]], hasMore: true) },
            { .onward($0, mark: 2, [parts[1]], hasMore: true) },
            { .onward($0, mark: 3, [parts[2]]) },
        ])
        let read = try await Self.read(NetworkDay.keeper(source.inputs))
        #expect(try NetworkDay.amount("GitHub", in: read.page) == "3.0 KB")
        #expect(source.marks == [nil, 1, 2])
    }

    /// The read is told to stop while the source has yet to give the second part. The first stays, the late second is
    /// not taken, and the next read asks for it again.
    @Test func `a read dropped between two parts keeps the first, and the next goes on from it`() async throws {
        let parts = try [60, 120].map { try NetworkDay.connection(after: $0) }
        let source = ScriptedLedger(holding: [2], [
            { .onward($0, mark: 1, [parts[0]], hasMore: true) },
            { .onward($0, mark: 2, [parts[1]]) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        let dropped = Task { await keeper.read(at: NetworkDay.now) }
        await source.gate.waitForArrivals(1)
        #expect(await keeper.page(isOpen: true) == nil, "a day told in part is never shown as the day")
        dropped.cancel()
        await source.gate.letOneThrough()
        #expect(await dropped.value == nil)
        let read = try await Self.read(keeper)
        #expect(try NetworkDay.amount("GitHub", in: read.page) == "2.0 KB")
        #expect(source.marks == [nil, 1, 1])
    }

    /// Two reads that go on from one position at once: whichever answers second finds that the ledger has moved on, and
    /// what it brings is not counted again.
    @Test func `what another read has gone past is not applied twice`() async throws {
        let (first, second) = try (NetworkDay.connection(after: 60), NetworkDay.connection(after: 120))
        let source = ScriptedLedger(holding: [2], [
            { .onward($0, mark: 1, [first]) },
            { .onward($0, mark: 2, [second]) },
            { .onward($0, mark: 2, [second]) },
            { .onward($0, mark: 2, []) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        _ = try await Self.read(keeper)
        let slow = Task { await keeper.read(at: NetworkDay.now) }
        await source.gate.waitForArrivals(1)
        let quick = try await Self.read(keeper)
        #expect(try NetworkDay.amount("GitHub", in: quick.page) == "2.0 KB")
        await source.gate.letOneThrough()
        #expect(await slow.value == nil)
        let after = try await Self.read(keeper)
        #expect(try NetworkDay.amount("GitHub", in: after.page) == "2.0 KB")
        #expect(source.marks == [nil, 1, 1, 2])
    }

    @Test func `a part that moves nothing on and says there is more is given up`() async throws {
        let part = try NetworkDay.connection(after: 60)
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [part], hasMore: true) },
            { .onward($0, mark: 1, [], hasMore: true) },
        ])
        #expect(await NetworkDay.keeper(source.inputs).read(at: NetworkDay.now) == nil)
        #expect(source.marks == [nil, 1])
    }

    // MARK: Another book

    /// At midnight, after an erase, with another list of browsers and when the store works its times out again, the
    /// source begins another book. Nothing of the one before is left, and a place on both keeps its row.
    @Test(arguments: [
        NetworkDay.book(midnight: NetworkDay.midnight.addingTimeInterval(86400)),
        NetworkDay.book(erased: NetworkDay.midnight.addingTimeInterval(7200)),
        NetworkDay.book(edition: 2),
    ])
    func `another book begins another ledger`(book: LedgerBook) async throws {
        let before = try [NetworkDay.connection(after: 60), NetworkDay.connection(after: 90, to: .npm)]
        let since = book.start.timeIntervalSince(NetworkDay.midnight)
        let after = try NetworkDay.connection(after: since + 60)
        let source = ScriptedLedger([
            { .onward($0, mark: 2, before) },
            { _ in LedgerInputs(book: book, mark: 1, inputs: [after], coverage: .exact) },
            { .onward($0, mark: 1, []) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        let first = try await Self.read(keeper)
        #expect(try NetworkDay.rows(first.page).count == 2)
        let second = try await Self.read(keeper)
        #expect(try NetworkDay.rows(second.page).count == 1)
        #expect(try NetworkDay.amount("GitHub", in: second.page) == "1.0 KB")
        #expect(try NetworkDay.rows(second.page).map(\.id) == NetworkDay.rows(first.page).prefix(1).map(\.id))
        // The next read goes on in the new book.
        _ = try await Self.read(keeper)
        #expect(source.marks == [nil, 2, 1])
    }

    // MARK: A source that gives what it was not asked for

    @Test func `inputs that go on from elsewhere are never applied, and the day is asked for once more`() async throws {
        let (first, other) = try (NetworkDay.connection(after: 60), NetworkDay.connection(after: 120, to: .npm))
        let elsewhere = LedgerInputs(book: NetworkDay.book(edition: 9), mark: 7, inputs: [], coverage: nil).position
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [first]) },
            { _ in LedgerInputs(after: elsewhere, mark: 8, inputs: [other], coverage: .exact) },
            { .onward($0, mark: 1, [first]) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        _ = try await Self.read(keeper)
        let read = try await Self.read(keeper)
        #expect(try NetworkDay.rows(read.page).count == 1 && NetworkDay.amount("GitHub", in: read.page) == "1.0 KB")
        #expect(source.marks == [nil, 1, nil])
    }

    @Test func `a source that never begins a book is given up at once`() async {
        let elsewhere = LedgerInputs(book: NetworkDay.book(), mark: 7, inputs: [], coverage: nil).position
        let source = ScriptedLedger([{ _ in
            LedgerInputs(after: elsewhere, mark: 8, inputs: [], coverage: .exact)
        }])
        #expect(await NetworkDay.keeper(source.inputs).read(at: NetworkDay.now) == nil)
        #expect(source.marks == [nil])
    }

    // MARK: Words

    @Test func `a row is worded again only when its place's facts change`() async throws {
        let inputs = try [
            NetworkDay.connection(after: 60), NetworkDay.connection(after: 90, to: .npm),
            NetworkDay.connection(after: 120, to: .npm),
        ]
        let source = ScriptedLedger([
            { .onward($0, mark: 2, Array(inputs.prefix(2))) },
            { .onward($0, mark: 2, []) },
            { .onward($0, mark: 3, [inputs[2]]) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        var worded: [Int] = []
        for _ in 0 ..< 3 {
            try await worded.append(Self.read(keeper).worded)
        }
        #expect(worded == [2, 0, 1])
    }

    /// The thirteen rows that show are worded, then the fifteen that "Show all" adds, and none of them asks the source
    /// for anything. A place keeps its number while the day lists it, whichever page it was last on.
    @Test func `only the rows that show are worded, and each keeps its number`() async throws {
        let network = try NetworkDay.network()
        let asked = Counter()
        let keeper = NetworkDay.keeper { position, moment in
            asked.add()
            return network.inputs(after: position, at: moment)
        }
        #expect(await keeper.page(isOpen: true) == nil, "nothing is held yet")
        let folded = try await Self.read(keeper)
        let calls = asked.value
        let opened = try #require(await keeper.page(isOpen: true))
        let again = try #require(await keeper.page(isOpen: false))
        let reopened = try #require(await keeper.page(isOpen: true))
        #expect(folded.worded == 13 && opened.worded == 15 && again.worded == 0)
        #expect(asked.value == calls)
        #expect([folded, opened, again, reopened].map(\.isOpen) == [false, true, false, true])
        #expect([folded, opened, again, reopened].map(\.number) == [1, 2, 3, 4])
        #expect(folded.page == again.page && opened.page == reopened.page, "the rows' numbers with them")
        let ids = try Set(NetworkDay.rows(opened.page).map(\.id))
        #expect(try ids.count == 28 && ids.isSuperset(of: NetworkDay.rows(folded.page).map(\.id)))
    }
}
