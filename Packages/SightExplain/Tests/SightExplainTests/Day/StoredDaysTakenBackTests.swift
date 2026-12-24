// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// A connection that was told of as it cannot be told of any more, since its row has changed: what was told goes with
/// its book, and the next one has it as it is, or not at all.
@Suite(.timeLimit(.minutes(20)))
struct StoredDaysTakenBackTests {
    /// Tells a page of two open connections, then changes the first one's row, and tells the page again.
    private static func page(
        _ change: @Sendable (inout MadeDay) throws -> Void
    ) async throws -> DayPage {
        var day = MadeDay()
        let run = try day.open(at: 0)
        try day.add(1, in: run, at: 10)
        try day.add(2, by: .program(2), to: .address(2), in: run, at: 20)
        try day.read(run, through: 100)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(page.records(of: 1).map(\.lastSeen) == [Clock.at(10), Clock.at(100)])
        try await store.change { day in
            try change(&day)
            try day.read(run, through: 160)
        }
        try await page.read(at: 160)
        #expect(page.books == 2)
        #expect(page.records(of: 2).last?.lastSeen == Clock.at(160), "the other one is told as before")
        return page
    }

    /// The page was told that it was open at 100, and it was over at 65.
    @Test func `one that ended before it was last told to be open is told with its end`() async throws {
        let page = try await Self.page { try $0.end(1, lastSeen: 60, at: 65) }
        #expect(page.records(of: 1).last?.end == ConnectionEnd(time: Clock.at(65), isExact: false))
        #expect(page.records(of: 1).allSatisfy { $0.lastSeen <= Clock.at(65) })
        #expect(page.latest?.unreadable == 0)
    }

    /// Its row says now what its source cannot know, which no page is told.
    @Test func `one that no page can say any more is gone, and counted`() async throws {
        let page = try await Self.page { day in
            try day.change(1) { try $0.with(bytes: .known(ByteCounts(sent: 1, received: 1))) }
        }
        #expect(page.records(of: 1).isEmpty)
        #expect(page.latest?.unreadable == 1)
    }

    /// The store has not cleared its place, and may have none to clear by the list it was given. The page's names say
    /// whose it is.
    @Test func `one that turns out a browser's loses its place, though the store has it still`() async throws {
        let page = try await Self.page { try $0.change(1, by: .browser) }
        #expect(page.records(of: 1).allSatisfy { $0.destination == .ofBrowser })
        #expect(page.records(of: 1).allSatisfy { $0.remote == .unknown(.notReported) })
        #expect(page.records(of: 1).count == 2 && page.latest?.unreadable == 0)
    }
}
