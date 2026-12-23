// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// What a row kept from an earlier read may not bring with it (views.md §15.4): a number that is another row's by now,
/// words of another time zone, what the source said before, or the number of a place that had left the list.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct LedgerKeeperRowTests {
    /// A read that is made and never published gives its numbers back, and the next read gives them out again. A row
    /// worded for the first has then the number of another place, and the card would leave one of the two out.
    @Test func `a row worded for a read that was dropped takes the next read's number`() async throws {
        let inputs = try [
            NetworkDay.connection(after: 60), NetworkDay.connection(after: 90, to: .npm),
            NetworkDay.connection(after: 120, to: .anthropic),
        ]
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [inputs[0]]) },
            { .onward($0, mark: 2, [inputs[1]]) },
            { .onward($0, mark: 3, [inputs[2]]) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        let published = try await LedgerKeeperTests.read(keeper)
        let dropped = try await LedgerKeeperTests.read(keeper, published.identities)
        #expect(try Self.numbers(dropped).count == 2)
        let next = try await Self.numbers(LedgerKeeperTests.read(keeper, published.identities))
        #expect(next.count == 3 && Set(next.values).count == 3)
        #expect(try next["Code hosting"] == Self.numbers(published)["Code hosting"])
    }

    /// The number of each row of a read, by its group: the places of these tests are each of another one.
    private static func numbers(_ read: LedgerKeeper.Read) throws -> [String: NetworkRow.Identity] {
        try Dictionary(uniqueKeysWithValues: NetworkDay.rows(read.page).map { ($0.group.title, $0.id) })
    }

    /// The person flies to Tokyo with Sight running: a time already on the page is said again in the time zone the Mac
    /// is in now, though nothing of its place has changed.
    @Test func `in another time zone the rows are worded again`() async {
        // The time zone is the whole process's, so it changes in a process of its own.
        await #expect(processExitsWith: .success) {
            try await LedgerKeeperRowTests.expectWordsOfTheTimeZone()
        }
    }

    private static func expectWordsOfTheTimeZone() async throws {
        let base = ActivityDemoTests.context
        let keeper = try LedgerKeeper(
            source: LedgerSource(inputs: { [network = NetworkDay.network()] in network.inputs(after: $0, at: $1) }),
            context: SentenceContext(reserved: base.reserved, suffixes: base.suffixes, formatter: SightFormatter(
                locale: base.formatter.locale, calendar: base.formatter.calendar, timeZone: .autoupdatingCurrent
            ))
        )
        move(to: "UTC")
        let first = try await LedgerKeeperTests.read(keeper)
        #expect(try times(first).contains("New today, 09:26"))
        let same = try await LedgerKeeperTests.read(keeper, first.identities)
        #expect(try same.worded == 0 && times(same) == times(first))
        move(to: "Asia/Tokyo")
        let moved = try await LedgerKeeperTests.read(keeper, same.identities)
        #expect(try times(moved).contains("New today, 18:26") && !times(moved).contains("New today, 09:26"))
    }

    /// Sets the time zone this process takes for the Mac's, which a formatter that follows it reads from then on.
    private static func move(to zone: String) {
        setenv("TZ", zone, 1)
        NSTimeZone.resetSystemTimeZone()
    }

    /// The First seen cells of a read's rows.
    private static func times(_ read: LedgerKeeper.Read) throws -> [String] {
        try NetworkDay.rows(read.page).map(\.firstSeen)
    }

    /// A day with nothing in it says "Nothing yet." while the system tells of every connection. Once its source only
    /// looks now and then, one could have been missed, and the same day no longer says so.
    @Test func `what the source says now is what counts, not what it said first`() async throws {
        let source = ScriptedLedger([
            { .onward($0, mark: 0, [], coverage: .exact) }, { .onward($0, mark: 0, [], coverage: .sampled) },
        ])
        let keeper = NetworkDay.keeper(source.inputs)
        let first = try await LedgerKeeperTests.read(keeper)
        #expect(first.summary?.headline?.text == "Nothing yet.")
        let second = try await LedgerKeeperTests.read(keeper, first.identities)
        #expect(second.summary?.headline?.text == "Sight has seen nothing go online today.")
        #expect(source.marks == [nil, 0])
    }

    /// Nothing is kept of a place that left the list, not its number either: back on a later day it is a new row.
    @Test func `a place that left the list is forgotten`() async throws {
        let (gitHub, npm) = try (NetworkDay.connection(after: 60), NetworkDay.connection(after: 90, to: .npm))
        let source = ScriptedLedger([[gitHub, npm], [gitHub], [gitHub, npm]].enumerated().map { edition, inputs in
            { _ in
                LedgerInputs(
                    book: NetworkDay.book(edition: UInt64(edition)), mark: 1, inputs: inputs, coverage: .exact
                )
            }
        })
        let keeper = NetworkDay.keeper(source.inputs)
        var identities = NetworkIdentities()
        var ids: [[String: NetworkRow.Identity]] = []
        for _ in 0 ..< 3 {
            let read = try await LedgerKeeperTests.read(keeper, identities)
            identities = read.identities
            try ids.append(Self.numbers(read))
        }
        #expect(ids.map(\.count) == [2, 1, 2])
        #expect(Set(ids.map { $0["Code hosting"] }).count == 1, "GitHub was on every page")
        #expect(ids[0]["Package registries"] != ids[2]["Package registries"])
    }
}
