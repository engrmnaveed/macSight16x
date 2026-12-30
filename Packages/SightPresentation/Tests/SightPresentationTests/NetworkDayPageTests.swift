// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// What page a day becomes (F4; views.md §15.5): a list, an empty day in words that say no more than was seen, or that
/// connections aren't visible; with the day's sentences, what does not show, and the Offline banner.
@Suite(.hangCeiling)
@MainActor
struct NetworkDayPageTests {
    static let nothingYet = "Nothing yet."

    /// The page of a source that gives these inputs once, read up to the moment they are asked for.
    static func page(
        _ inputs: [BurstGrouper.Input],
        in book: LedgerBook = NetworkDay.book(),
        coverage: Coverage? = .exact,
        isOpen: Bool = false,
        isOffline: Bool = false
    ) async throws -> NetworkPage {
        let given = LedgerInputs.onward(nil, in: book, mark: 1, inputs, coverage: coverage)
        let keeper = NetworkDay.keeper { given.read(through: $1) }
        return try #require(await keeper.read(at: NetworkDay.now, isOpen: isOpen, isOffline: isOffline)).page
    }

    /// A list's first sentence and the lines under it.
    static func sentences(_ page: NetworkPage) throws -> [String?] {
        let list = try NetworkDay.list(page)
        return [list.headline] + list.notes
    }

    /// A time of the day in which connections may have been missed.
    static func gap(
        from: Date,
        to: Date,
        _ reason: Observed<GapReason> = .known(.notRunning)
    ) throws -> BurstGrouper.Input {
        try .gap(#require(StreamGap(stream: .connections, from: from, to: to, reason: reason)))
    }

    // MARK: The sample day

    @Test func `the sample day is B9's, with its sentences and what does not show`() async throws {
        let list = try await NetworkDay.list(NetworkDay.page())
        #expect(list.headline == "Sight saw this Mac talk to 26 services today.")
        #expect(list.stopped == "At least 1 address Sight doesn't recognize was stopped.")
        #expect(list.notes.count == 4 && list.closing == nil && list.notListed.isEmpty && !list.isOffline)
        #expect(list.ledger.rows.count == 13 && list.fold?.showAll == "Show all 28")
        #expect(list.fold?.words.hasPrefix("15 more services") == true, "\(list.fold?.words ?? "")")
        let opened = try await NetworkDay.list(NetworkDay.page(isOpen: true))
        #expect(opened.ledger.rows.count == 28 && opened.fold == nil)
        #expect(opened.headline == list.headline && opened.notes == list.notes)
    }

    // MARK: A day with places

    @Test func `a day with one place says that more will appear`() async throws {
        let list = try await NetworkDay.list(Self.page([NetworkDay.connection(after: 60)]))
        #expect(list.headline == "This Mac has talked to 1 service so far.")
        #expect(list.closing == "More appear as apps and agents go online.")
        #expect(list.stopped == nil && list.notes.isEmpty && list.fold == nil && list.ledger.rows.count == 1)
    }

    /// The person's browsers, whose places are not kept, and another account's: rows with nothing the sentence counts.
    @Test func `a day whose places are none of them counted has rows and notes and no sentence`() async throws {
        let inputs = try ActivityDemoTests.activity().inputs(through: NetworkDay.now).filter { input in
            guard case let .connection(record) = input else { return false }
            return record.destination == .ofBrowser || record.subject.account == .another
        }
        let list = try await NetworkDay.list(Self.page(inputs))
        #expect(list.headline == nil && list.stopped == nil && list.ledger.rows.count == 2)
        #expect(list.notes.suffix(2) == [
            "Sight doesn't keep what the apps on your list of browsers are connected to, so those places aren't "
                + "counted.",
            "Another account's places aren't counted.",
        ])
    }

    @Test func `that the day began at an erase comes from its book`() async throws {
        let late = try NetworkDay.connection(after: 15 * 3600)
        let page = try await Self.page([late], in: NetworkDay.book(erased: NetworkDay.at(14, 0)))
        #expect(try Self.sentences(page) == [
            "This Mac has talked to 1 service since 14:00.",
            "You erased the activity at 14:00, so nothing from before then is here.",
        ])
    }

    @Test func `the hours before Sight first ran come as a gap of its first day`() async throws {
        let gap = try #require(ObservationGap.beforeFirstRun(
            midnight: NetworkDay.midnight, firstRun: NetworkDay.at(14, 0), erased: nil
        ))
        let page = try await Self.page([
            .gap(StreamGap(stream: .connections, gap: gap)), NetworkDay.connection(after: 15 * 3600),
        ])
        #expect(try Self.sentences(page) == [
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
        let page = try await Self.page([
            .gap(StreamGap(stream: .connections, gap: gap)), NetworkDay.connection(after: 15 * 3600),
        ], in: NetworkDay.book(erased: erased))
        #expect(try Self.sentences(page) == [
            "Sight has seen this Mac talk to 1 service since 09:00.",
            "You erased the activity at 09:00, so nothing from before then is here.",
            "Sight wasn't running from 09:00 to 14:00, so any connections made then may not be counted.",
        ])
    }

    /// A gap read back from a store may have no reason. The day is still what Sight saw, and the note claims none.
    @Test func `a gap whose reason is not known is said without one`() async throws {
        let gap = try Self.gap(from: NetworkDay.at(3, 25), to: NetworkDay.at(7, 41), .unknown(.notReported))
        let note = "Sight wasn't looking from 03:25 to 07:41, so any connections made then may not be counted."
        let page = try await Self.page([gap, NetworkDay.connection(after: 15 * 3600)])
        #expect(try Self.sentences(page) == ["Sight saw this Mac talk to 1 service today.", note])
        let empty = NetworkEmpty(title: "Sight has seen nothing go online today.", notes: [note])
        #expect(try await NetworkDay.empty(Self.page([gap])) == empty)
    }

    // MARK: A day with none

    /// F4's Empty: every connection would have been told of, so Sight can say that there was none.
    @Test func `an empty day that was watched whole says Nothing yet`() async throws {
        let empty = try await NetworkDay.empty(Self.page([]))
        #expect(empty == NetworkEmpty(
            title: Self.nothingYet,
            detail: "Destinations appear here as soon as something on your Mac goes online."
        ))
    }

    /// "Nothing yet." is never said over a time of the day Sight missed, or where it only looked now and then, and what
    /// may have been missed is said with it.
    @Test func `an empty day that may have missed something never says Nothing yet`() async throws {
        let gap = try Self.gap(from: NetworkDay.at(3, 25), to: NetworkDay.at(7, 41))
        let seen = "Sight has seen nothing go online today."
        let missed = "Sight wasn't running from 03:25 to 07:41, so any connections made then may not be counted."
        let looked = "Sight looks at intervals, so short connections can be missed."
        #expect(try await NetworkDay.empty(Self.page([gap])) == NetworkEmpty(title: seen, notes: [missed]))
        #expect(try await NetworkDay.empty(Self.page([], coverage: .sampled))
            == NetworkEmpty(title: seen, notes: [looked]))
        let both = try await NetworkDay.empty(Self.page([gap], coverage: .sampled))
        #expect(both.title == seen && both.detail == nil && Set(both.notes) == [missed, looked])
    }

    /// Nothing was watching, so nothing is said of the day.
    @Test(arguments: [nil, Coverage.unavailable])
    func `a day nothing was watching is Unavailable`(coverage: Coverage?) async throws {
        #expect(try await Self.page([], coverage: coverage)
            == .unavailable(NetworkUnavailable(title: "Connections aren't visible yet.")))
    }

    // MARK: Offline

    @Test func `offline is said of a list and of an empty day, which read the same but for it`() async throws {
        let inputs = try [NetworkDay.connection(after: 60)]
        let list = try await NetworkDay.list(Self.page(inputs, isOffline: true))
        let online = try await NetworkDay.list(Self.page(inputs))
        #expect(list.isOffline && !online.isOffline)
        #expect(list.ledger == online.ledger && list.headline == online.headline && list.closing == online.closing)
        #expect(try await NetworkDay.empty(Self.page([], isOffline: true)).isOffline)
        #expect(try await Self.page([], coverage: nil, isOffline: true)
            == .unavailable(NetworkUnavailable(title: "Connections aren't visible yet.")))
    }

    // MARK: A crowded day

    /// More places than the list ever shows: "Show the first 200", never "all", and after it no button, and the line
    /// still says how many do not show.
    @Test func `of more places than the list shows, the button and the line say so`() async throws {
        let inputs = try NetworkDay.crowd(230)
        let folded = try await NetworkDay.list(Self.page(inputs))
        #expect(folded.ledger.rows.count == 12)
        #expect(folded.fold == NetworkFold(
            words: "218 more services, all in scope or allowed.", showAll: "Show the first 200"
        ))
        let open = try await NetworkDay.list(Self.page(inputs, isOpen: true))
        #expect(open.ledger.rows.count == 200)
        #expect(open.fold == NetworkFold(words: "30 more services, all in scope or allowed.", showAll: nil))
    }

    /// Places that are counted and not listed are a list too, whatever its rows.
    @Test func `places that are only counted make a list, never an empty day`() throws {
        for card in [NetworkList.Card.byPlace(NetworkLedger(rows: [])), .byProgram(NetworkPrograms(rows: []))] {
            let page = NetworkPage(
                day: nil, card: card, fold: nil, notListed: ["And 3 more places, not listed here."], isOffline: false
            )
            #expect(try NetworkDay.list(page).notListed.count == 1)
        }
    }
}
