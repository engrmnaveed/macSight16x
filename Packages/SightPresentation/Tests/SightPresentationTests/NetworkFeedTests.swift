// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// When the Network feed reads and what it publishes (views.md §15.4): only while Network can be seen, off the main
/// actor, and never a read that something later made stale. `NetworkFeedLimitTests` holds what a source that is slow,
/// or never answers, cannot do, `NetworkFeedOpenTests` what "Show all" does, `NetworkDayPageTests` what page a day
/// becomes, and `LedgerKeeperTests` how its ledger is kept. A test waits for things to happen, never for time to pass,
/// and has a limit, so that one waiting for what never comes fails.
@Suite(.hangCeiling)
@MainActor
struct NetworkFeedTests {
    typealias Clock = ActivityFeedTests.Clock

    // MARK: - The sample day

    /// B9 at 10:02 as the ledger's words give it, all 28 rows after "Show all". The four rows written out are one of
    /// each form.
    @Test func `at 10:02 the card is the sample day's, row by row`() async throws {
        let rows = try await NetworkDay.rows(NetworkDay.page(isOpen: true)).map(NetworkDay.cells)
        let expected = try NetworkRowMappingTests.rows().map { NetworkDay.cells($0.row) }
        #expect(rows == expected && rows.count == 28)
        let host = "An address Sight doesn't recognize. Owner not known."
        for row in [
            "Code hosting | GitHub / GitHub | Codex, Cursor, and Claude Code | At least 28 MB | Seen before | In scope",
            "Browsers | Not kept / Sight doesn't keep what browsers are connected to. | Safari | At least 92 MB "
                + "| Not kept | Allowed",
            "Unrecognized | Another account on this Mac / 192.0.2.17 | Not known | At least 12 KB sent | Not known "
                + "| Seen only",
            "Unrecognized | files.drop.example / \(host) | Claude Code | Not known | New today, 09:40 "
                + "| Stopped by you",
        ] {
            #expect(rows.contains(row), "\(row)")
        }
    }

    /// The groups stand together and in the ledger's order, so each is named once on the card.
    @Test func `each group of the sample day stands in one place`() async throws {
        let kinds = try await NetworkDay.rows(NetworkDay.page(isOpen: true)).map(\.group.kind)
        let runs = kinds.reduce(into: [NetworkGroup.Kind]()) { runs, kind in
            if runs.last != kind {
                runs.append(kind)
            }
        }
        #expect(runs == [
            .modelProviders, .codeHosting, .packageRegistries, .messaging, .analytics, .thisMac, .browsers,
            .unrecognized,
        ])
    }

    @Test func `no identity says anything of its place`() async throws {
        let rows = try await NetworkDay.rows(NetworkDay.page(isOpen: true))
        #expect(rows.allSatisfy { UInt64($0.id.rawValue) != nil })
        #expect(Set(rows.map(\.id)).count == rows.count)
    }

    // MARK: - Reading

    @Test func `nothing is read until Network can be seen, and then once`() async throws {
        let network = try NetworkDay.network()
        let feed = NetworkDay.feed { network.inputs(after: $0, at: $1) }
        feed.refresh()
        feed.setShown(false)
        await feed.settle()
        #expect(feed.page == nil && feed.started == 0)
        feed.setShown(true)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.started == 1 && feed.published == 1)
        #expect(try NetworkDay.rows(feed.page).count == 13)
    }

    /// Later in the day there are more places and larger amounts, and a place that shows on both pages is one row.
    @Test func `later the rows have moved on and keep their identities`() async throws {
        let network = try NetworkDay.network()
        let clock = Clock(NetworkDay.at(8, 40))
        let feed = NetworkDay.feed(clock: clock) { network.inputs(after: $0, at: $1) }
        feed.setShown(true)
        await feed.settle()
        let first = try NetworkDay.rows(feed.page)
        clock.set(NetworkDay.now)
        feed.refresh()
        await feed.settle()
        let second = try NetworkDay.rows(feed.page)
        #expect(second.count == 13 && first.count < second.count && feed.published == 2)
        let ids = Dictionary(uniqueKeysWithValues: second.map { (NetworkDay.service($0), $0.id) })
        let onBoth = first.filter { ids[NetworkDay.service($0)] != nil }
        #expect(!onBoth.isEmpty && onBoth.allSatisfy { ids[NetworkDay.service($0)] == $0.id })
        #expect(try await second.map(NetworkDay.cells) == NetworkDay.rows(NetworkDay.page()).map(NetworkDay.cells))
    }

    @Test func `a page that reads the same is not published again`() async throws {
        let network = try NetworkDay.network()
        let feed = NetworkDay.feed { network.inputs(after: $0, at: $1) }
        feed.setShown(true)
        await feed.settle()
        feed.refresh()
        await feed.settle()
        feed.setShown(false)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.finished == 3 && feed.published == 1)
    }

    /// Hidden, the feed keeps its ledger: shown again it asks only for what the day gained meanwhile, and the page it
    /// had stands until that is in.
    @Test func `shown again, it goes on from the day it had`() async throws {
        let inputs = try [60, 120].map { try NetworkDay.connection(after: $0) }
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [inputs[0]]) }, { .onward($0, mark: 2, [inputs[1]]) },
        ])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await feed.settle()
        feed.setShown(false)
        feed.setShown(true)
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "1.0 KB")
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "2.0 KB")
        #expect(source.marks == [nil, 1])
    }

    @Test func `with the clock set back the page is the earlier moment's`() async throws {
        let network = try NetworkDay.network()
        let clock = Clock(NetworkDay.now)
        let feed = NetworkDay.feed(clock: clock) { network.inputs(after: $0, at: $1) }
        feed.setShown(true)
        await feed.settle()
        clock.set(NetworkDay.at(8, 30))
        feed.refresh()
        await feed.settle()
        let earlier = try await NetworkDay.rows(NetworkDay.page(at: NetworkDay.at(8, 30)))
        #expect(try NetworkDay.rows(feed.page).map(NetworkDay.cells) == earlier.map(NetworkDay.cells))
    }

    @Test func `the source is never read on the main thread`() async throws {
        let network = try NetworkDay.network()
        let onMain = Mutex<[Bool]>([])
        let feed = NetworkDay.feed { position, moment in
            onMain.withLock { $0.append(pthread_main_np() != 0) }
            return network.inputs(after: position, at: moment)
        }
        feed.setShown(true)
        await feed.settle()
        #expect(onMain.withLock { $0 } == [false])
    }

    /// Each thing that hides the window hides Network, and another section does.
    @Test(arguments: SystemPresenceTests.Hider.allCases)
    func `whatever hides the window stops the reads`(hider: SystemPresenceTests.Hider) async throws {
        let network = try NetworkDay.network()
        let feed = NetworkDay.feed { network.inputs(after: $0, at: $1) }
        var presence = SystemPresence(windowIsOpen: true, section: .network)
        feed.setShown(presence.canBeSeen(.network))
        await feed.settle()
        #expect(feed.started == 1)
        hider.apply(true, to: &presence)
        feed.setShown(presence.canBeSeen(.network))
        feed.refresh()
        await feed.settle()
        #expect(feed.started == 1 && !feed.isShown && feed.page != nil)
        hider.apply(false, to: &presence)
        presence.section = .agents
        feed.setShown(presence.canBeSeen(.network))
        feed.refresh()
        await feed.settle()
        #expect(feed.started == 1)
        presence.section = .network
        feed.setShown(presence.canBeSeen(.network))
        await feed.settle()
        #expect(feed.started == 2)
    }

    // MARK: - Stale, hidden and closed reads

    /// Three reads asked for while the first is still out: the second is dropped before it begins and never asks the
    /// source, the third waits for neither, and the page is the third's. The first's late answer is not counted with
    /// it, though both went on from the same position.
    @Test func `a read made stale by a later one changes nothing`() async throws {
        let inputs = try [60, 120].map { try NetworkDay.connection(after: $0) }
        let source = ScriptedLedger(holding: [1, 2], [
            { .onward($0, mark: 1, [inputs[0]]) },
            { .onward($0, mark: 2, inputs) },
            { .onward($0, mark: 2, []) },
        ])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.refresh()
        feed.refresh()
        await source.gate.waitForArrivals(2)
        await source.gate.letOneThrough()
        await AgentsDay.waits { feed.finished == 1 }
        #expect(feed.page == nil && feed.finished == 1)
        await source.gate.letOneThrough()
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "2.0 KB")
        feed.refresh()
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "2.0 KB")
        #expect(source.marks == [nil, nil, 2] && feed.started == 3 && feed.published == 1)
    }

    /// A read can be whole when another is asked for, with the main actor yet to come to it: it is dropped as well.
    @Test func `a read that was made before it was dropped is not published either`() async throws {
        let network = try NetworkDay.network()
        let made = try #require(
            await NetworkDay.keeper { network.inputs(after: $0, at: $1) }.read(at: NetworkDay.now)
        )
        let feed = NetworkDay.feed { network.inputs(after: $0, at: $1) }
        feed.setShown(true)
        feed.refresh()
        // Nothing waits from here on, so neither of the two reads asked for has begun.
        feed.finish(made, request: 1)
        #expect(feed.page == nil && feed.published == 0)
        feed.finish(made, request: 2)
        #expect(feed.page == made.page && feed.published == 1)
    }

    @Test func `hidden while a read is out, nothing of it is published, and shown again it reads anew`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let source = ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.setShown(false)
        #expect(source.stopped.value == 1, "the read that is out is told to stop")
        await source.gate.letOneThrough()
        await feed.settle()
        #expect(feed.page == nil && feed.finished == 1 && feed.published == 0)
        feed.setShown(true)
        await feed.settle()
        #expect(try NetworkDay.amount("GitHub", in: feed.page) == "1.0 KB")
        #expect(source.marks == [nil, nil], "what the dropped read brought was not kept")
    }

    @Test func `closed while a read is out, it publishes nothing more and reads nothing more`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let source = ScriptedLedger(holding: [1], [{ .onward($0, mark: 1, [input]) }])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await source.gate.waitForArrivals(1)
        feed.close()
        await source.gate.letOneThrough()
        await feed.settle()
        feed.setShown(true)
        feed.refresh()
        await feed.settle()
        #expect(feed.page == nil && feed.started == 1 && feed.published == 0 && source.marks.count == 1)
    }

    // MARK: - No source, and a day with nothing

    /// Before the app has a source of connections the section says so, at once, in F4's words, and reads nothing.
    @Test func `with no source it is Unavailable at once and reads nothing`() async {
        let page = NetworkPage.unavailable(NetworkUnavailable(title: "Connections aren't visible yet."))
        let made = NetworkFeed(
            source: nil, running: nil, context: ActivityDemoTests.context, refresh: .everyMinute, now: { .now }
        )
        for feed in [made, NetworkFeed.unavailable()] {
            #expect(feed.page == page)
            feed.setShown(true)
            feed.refresh()
            await feed.settle()
            #expect(feed.page == page && feed.started == 0)
        }
    }

    /// Midnight passes under a page with rows: the new day is an empty page in words, never an empty card.
    @Test func `a day with nothing in it yet is an empty page`() async throws {
        let input = try NetworkDay.connection(after: 60)
        let next = NetworkDay.book(midnight: NetworkDay.midnight.addingTimeInterval(86400))
        let source = ScriptedLedger([
            { .onward($0, mark: 1, [input]) },
            { _ in .onward(nil, in: next, mark: 0, []) },
        ])
        let feed = NetworkDay.feed(source.inputs)
        feed.setShown(true)
        await feed.settle()
        #expect(try NetworkDay.rows(feed.page).count == 1)
        feed.refresh()
        await feed.settle()
        #expect(try NetworkDay.empty(feed.page).title == "Nothing yet." && feed.published == 2)
    }

    // MARK: - The rows' numbers

    @Test func `a number is kept while the day lists its place and never given to another`() throws {
        let records = try [NetworkDay.Site.gitHub, .npm].map { try #require($0.records().first) }
        let places = records.map { NetworkIdentities.Key.place(LedgerPlace($0.destination, account: .person)) }
        var identities = NetworkIdentities()
        let first = identities.identity(of: places[0])
        #expect(identities.identity(of: places[0]) == first)
        #expect(identities.identity(of: places[1]) != first)
        identities.keep(places)
        #expect(identities.identity(of: places[0]) == first, "listed, whether it shows or not")
        identities.keep([places[0]])
        #expect(identities.identity(of: places[0]) == first)
        let again = identities.identity(of: places[1])
        #expect(again == NetworkRow.Identity("3"), "gone from the day for a read, it has a new number")
    }
}
