// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightFlows
import SightNet
import Testing

/// What a page is told while the store gives no connections.
@Suite(.timeLimit(.minutes(20)))
struct StoredDaysClosedTests {
    /// A day with two open connections of one run, read through 100, and a gap before it.
    private static func made() throws -> (day: MadeDay, run: FlowRunID) {
        var day = MadeDay()
        try day.end(day.open(at: -200), at: -50)
        try day.gap(-50, 5)
        let run = try day.open(at: 5)
        try day.add(1, in: run, at: 10)
        try day.add(2, by: .program(2), to: .address(2), in: run, at: 20)
        try day.read(run, through: 100)
        return (day, run)
    }

    /// Every start begins like this, until the browsers are named.
    @Test func `a day that is closed says when Sight looked, and begins again with its connections`() async throws {
        let store = try DayStore(Self.made().day)
        await store.close(.clearing(.underWay))
        var page = DayPage(over: store)
        let first = try await page.read(at: 100)
        #expect(first.closed == .clearing)
        #expect(page.records.isEmpty)
        #expect(page.gaps.map(\.from) == [Clock.at(-50)])
        #expect(page.inputs.contains { $0.isLookedOnly })
        // Without its connections it was not read at all.
        #expect(page.readThrough == nil)

        // It is one book for as long as it lasts.
        let second = try await page.read(at: 160)
        #expect(second.closed == .clearing && page.books == 1)

        await store.close(nil)
        let open = try await page.read(at: 220)
        #expect(open.closed == nil && page.books == 2)
        #expect(Set(page.records.map(\.id)) == Set([1, 2].map(MadeDay.id)))
        #expect(page.readThrough == 100)
    }

    /// The browsers have changed: what was told of where one connected must not stay.
    @Test func `a day that is closed later takes its connections away`() async throws {
        let store = try DayStore(Self.made().day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(!page.records.isEmpty)
        await store.close(.clearing(.failed(.noRoom(needed: 4096))))
        let telling = try await page.read(at: 160)
        #expect(telling.closed == .noRoom(needed: 4096))
        #expect(page.books == 2 && page.records.isEmpty)
    }

    /// The store closes between two parts of the first read.
    @Test func `a day that closes while it is read is told without its connections`() async throws {
        let store = try DayStore(Self.made().day)
        var page = DayPage(over: store, partSize: 1)
        let first = try await page.days.tell(from: nil, at: Clock.at(100))
        #expect(first.inputs.hasMore)
        page.take(first)
        await store.close(.clearing(.underWay))
        let next = try await page.read(at: 100)
        #expect(next.closed == .clearing && !next.inputs.hasMore)
        #expect(page.books == 2 && page.records.isEmpty)
        await store.close(nil)
        try await page.read(at: 100)
        #expect(Set(page.records.map(\.id)) == Set([1, 2].map(MadeDay.id)))
    }

    @Test(arguments: [FlowReadError.readFailed, .unavailable])
    func `a frame failure during clearing cannot revive the old addresses`(_ error: FlowReadError) async throws {
        let store = try DayStore(Self.made().day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        let before = page.position
        #expect(!page.records.isEmpty)
        await store.close(.clearing(.underWay))
        await store.failFrame(error)
        let next = try await page.read(at: 160)
        #expect(next.closed == .notReadable && next.inputs.follows == nil)
        #expect(page.records.isEmpty && page.books == 2)
        #expect(await page.days.room.isEmpty)
        let later = try await page.days.tell(from: before, at: Clock.at(220))
        #expect(later.inputs.follows == nil && later.closed == .notReadable)
        #expect(await page.days.retainedBytes == 0)
    }

    /// A read that fails once takes nothing from the page.
    @Test(arguments: [FlowReadError.readFailed, .unavailable])
    func `a store that cannot be read leaves the page what it has`(_ error: FlowReadError) async throws {
        let (day, run) = try Self.made()
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        let told = page.records.count
        await store.fail(error)
        let telling = try await page.read(at: 160)
        #expect(telling.closed == .notReadable)
        #expect(page.books == 1 && page.records.count == told && page.readThrough == 100)

        await store.fail(nil)
        try await store.change { try $0.read(run, through: 220) }
        let next = try await page.read(at: 220)
        #expect(next.closed == nil && page.books == 1 && page.readThrough == 220)
    }

    @Test func `a page that has nothing gets an empty day where the store cannot be read`() async throws {
        let store = try DayStore(Self.made().day)
        await store.fail(.readFailed)
        var page = DayPage(over: store)
        let telling = try await page.read(at: 100)
        #expect(telling.closed == .notReadable)
        #expect(page.inputs.count == 1 && page.readThrough == nil)
        #expect(page.position?.book.start == Clock.start)
        await store.fail(nil)
        let next = try await page.read(at: 160)
        #expect(next.closed == nil && page.records.count == 4)
    }

    @Test(arguments: [
        (FlowReadError.clearing(.underWay), PastClosed.clearing),
        (.clearing(.failed(.noRoom(needed: 9))), .noRoom(needed: 9)),
        (.clearing(.failed(.noRoom(needed: nil))), .noRoom(needed: nil)),
        (.clearing(.failed(.databaseFailed)), .clearingFailed),
        (.unavailable, .notReadable),
        (.readFailed, .notReadable),
    ])
    func `each reason of the store has its own`(error: FlowReadError, closed: PastClosed) {
        #expect(PastClosed(error) == closed)
    }

    // MARK: - What could not be read

    /// While something could not be read every total is the least there may have been, and the page is told how much.
    @Test func `what could not be read is counted`() async throws {
        let made = try Self.made()
        var day = made.day
        day.unreadableRows = 2
        day.unreadableFrame = 1
        // Its provider did not say where it went.
        try day.add(3, to: MadeFacts(remote: .unknown(.notReported)), in: made.run, at: 30)
        let store = DayStore(day)
        var page = DayPage(over: store)
        try await page.read(at: 100)
        #expect(page.latest?.unreadable == 4)
        #expect(page.records(of: 3).isEmpty)
        // A gap may have been inside a run that cannot be read, so why it was one is not said.
        #expect(page.gaps.map(\.reason) == [.unknown(.notReported)])
    }

    // MARK: - No store at all

    @Test func `a store that did not open gives one empty day that says so`() async throws {
        let state = ObserverState(.observing, since: nil, processesNotRead: .known(0))
        let midnight = DayStart(Clock.start)
        let source = DaySource.notOpened(
            browsers: BrowserSessions(),
            sources: [.sampling], names: { .made }, dayStart: { _ in midnight.latest }, state: { state }
        )
        let first = try await source.tell(from: nil, at: Clock.at(10))
        #expect(first.closed == .notOpened && first.inputs.follows == nil)
        #expect(first.inputs.inputs.count == 1 && first.begun.isEmpty)
        let second = try await source.tell(from: first.inputs.position, at: Clock.at(70))
        #expect(second.inputs.follows == first.inputs.position)
        #expect(second.inputs.position == first.inputs.position)
        // The next day is another.
        midnight.set(Clock.at(86400))
        let third = try await source.tell(from: second.inputs.position, at: Clock.at(86410))
        #expect(third.inputs.follows == nil && third.inputs.position.book.start == Clock.at(86400))
        // What is live goes on.
        #expect(await source.state() == state)
        #expect(!source.coverage.canKnow(.hostName))
    }

    @Test func `closing a look releases its positions and cannot clear a later look`() async throws {
        let days = try DayPage.days(over: DayStore(Self.made().day))
        let browsers = BrowserSessions()
        let (first, next) = (UUID(), UUID())
        func read(_ owner: UUID) async throws {
            let source = days.source(browsers: browsers, positionsOf: owner) {
                ObserverState(.observing, since: nil, processesNotRead: .known(0))
            }
            _ = try await source.tell(from: nil, at: Clock.at(100))
        }
        try await read(first)
        #expect(await days.retainedBytes > 0)
        await days.forget(positionsOf: first)
        #expect(await days.retainedBytes == 0)
        try await read(next)
        await days.forget(positionsOf: first)
        #expect(await days.retainedBytes > 0)
        _ = await browsers.include([SessionID(rawValue: UUID())], of: browsers.edition.day)
        try await StoredDaysTests.eventually { await days.retainedBytes == 0 }
        try await read(next)
        #expect(await days.retainedBytes > 0)
        await days.forget(positionsOf: next)
        #expect(await days.retainedBytes == 0)
    }
}
