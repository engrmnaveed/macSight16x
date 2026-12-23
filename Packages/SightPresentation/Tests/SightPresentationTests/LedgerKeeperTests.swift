// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// How the day's ledger is kept from read to read (views.md §15.4): each input counted once, whatever is dropped,
/// given in parts or told again; and a row worded again only when its place's facts change.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct LedgerKeeperTests {
    /// A read, or a failed test when there was nothing to give.
    static func read(
        _ keeper: LedgerKeeper, at moment: Date = NetworkDay.now, _ identities: NetworkIdentities = .init()
    ) async throws -> LedgerKeeper.Read {
        try #require(await keeper.read(at: moment, identities: identities))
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
        var identities = NetworkIdentities()
        for moment in [
            NetworkDay.at(3, 10), NetworkDay.at(3, 30), NetworkDay.at(8, 40), NetworkDay.at(9, 39, 58),
            NetworkDay.at(9, 40, 20), NetworkDay.at(9, 41), NetworkDay.now,
        ] {
            let read = try await Self.read(keeper, at: moment, identities)
            identities = read.identities
            let whole = try await NetworkDay.page(at: moment)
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
        let dropped = Task { await keeper.read(at: NetworkDay.now, identities: .init()) }
        await source.gate.waitForArrivals(1)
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
        let slow = Task { await keeper.read(at: NetworkDay.now, identities: .init()) }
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
        #expect(await NetworkDay.keeper(source.inputs).read(at: NetworkDay.now, identities: .init()) == nil)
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
        let second = try await Self.read(keeper, first.identities)
        #expect(try NetworkDay.rows(second.page).count == 1)
        #expect(try NetworkDay.amount("GitHub", in: second.page) == "1.0 KB")
        #expect(try NetworkDay.rows(second.page).map(\.id) == NetworkDay.rows(first.page).prefix(1).map(\.id))
        // The next read goes on in the new book.
        _ = try await Self.read(keeper, second.identities)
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
        #expect(await NetworkDay.keeper(source.inputs).read(at: NetworkDay.now, identities: .init()) == nil)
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
        var identities = NetworkIdentities()
        for _ in 0 ..< 3 {
            let read = try await Self.read(keeper, identities)
            identities = read.identities
            worded.append(read.worded)
        }
        #expect(worded == [2, 0, 1])
    }

    // MARK: What the day's sentences need

    @Test func `the sample day's sentences are those of its ledger`() async throws {
        let network = try NetworkDay.network()
        let read = try await Self.read(NetworkDay.keeper { network.inputs(after: $0, at: $1) })
        let summary = try #require(read.summary)
        #expect(summary.headline?.text == "Sight saw this Mac talk to 26 services today.")
        #expect(summary.notes.count == 4)
    }

    /// The day's first sentence and the lines under it, from a source that gives these inputs.
    private static func sentences(
        _ inputs: [BurstGrouper.Input], in book: LedgerBook = NetworkDay.book(), coverage: Coverage? = .exact
    ) async throws -> [String?] {
        let given = LedgerInputs(book: book, mark: 1, inputs: inputs, coverage: coverage)
        let read = try await read(NetworkDay.keeper { _, _ in given })
        #expect((read.page == nil) == inputs.isEmpty, "a day with no row has no page, never an empty card")
        let summary = try #require(read.summary)
        return [summary.headline?.text] + summary.notes.map(\.text)
    }

    @Test func `that the day began at an erase comes from its book`() async throws {
        let late = try NetworkDay.connection(after: 15 * 3600)
        let sentences = try await Self.sentences([late], in: NetworkDay.book(erased: NetworkDay.at(14, 0)))
        #expect(sentences == [
            "This Mac has talked to 1 service since 14:00.",
            "You erased the activity at 14:00, so nothing from before then is here.",
        ])
    }

    @Test func `the hours before Sight first ran come as a gap of its first day`() async throws {
        let gap = try #require(ObservationGap.beforeFirstRun(
            midnight: NetworkDay.midnight, firstRun: NetworkDay.at(14, 0), erased: nil
        ))
        let sentences = try await Self.sentences([
            .gap(StreamGap(stream: .connections, gap: gap)), NetworkDay.connection(after: 15 * 3600),
        ])
        #expect(sentences == [
            "Sight saw this Mac talk to 1 service today.",
            "Sight wasn't running from 00:00 to 14:00, so any connections made then may not be counted.",
        ])
    }

    /// Sight quit before the erase was over, and next ran five hours later.
    @Test func `so do the hours between an erase and the next run`() async throws {
        let erased = NetworkDay.at(9, 0)
        let gap = try #require(ObservationGap.beforeFirstRun(
            midnight: NetworkDay.midnight, firstRun: NetworkDay.at(14, 0), erased: erased
        ))
        let sentences = try await Self.sentences([
            .gap(StreamGap(stream: .connections, gap: gap)), NetworkDay.connection(after: 15 * 3600),
        ], in: NetworkDay.book(erased: erased))
        #expect(sentences == [
            "Sight has seen this Mac talk to 1 service since 09:00.",
            "You erased the activity at 09:00, so nothing from before then is here.",
            "Sight wasn't running from 09:00 to 14:00, so any connections made then may not be counted.",
        ])
    }

    /// A day with no connection cannot say whether there was none or one could have been missed: its source does.
    @Test func `what a day with nothing says goes by its source's coverage`() async throws {
        #expect(try await Self.sentences([]) == ["Nothing yet."])
        #expect(try await Self.sentences([], coverage: .sampled) == [
            "Sight has seen nothing go online today.",
            "Sight looks at intervals, so short connections can be missed.",
        ])
        #expect(try await Self.sentences([], coverage: nil) == [nil], "the page says its state")
    }
}
