// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the ledger must not hold: where a browser connected (decision 98), and anything of another account's
/// connection but its address (decision 62 a).
struct DestinationLedgerPrivacyTests {
    let browser: Subject
    let app: Subject

    init() throws {
        browser = try Actors.app("browser-a")
        app = try Actors.app("app-a")
    }

    // MARK: What is not kept

    /// The browsers' connections are in one entry, and those of programs that could not be told from one in another.
    @Test(arguments: [(Destination.ofBrowser, LedgerPlace.Site.browsers), (.notKept, .notKept)])
    func `every connection whose destination is not kept is in one entry, which holds no place`(
        _ destination: Destination,
        _ site: LedgerPlace.Site
    ) throws {
        let other = try Actors.app("browser-b")
        let day = try Ledgers.day(of: [
            Record(browser, destination), Record(browser, destination).with { $0.firstSeen = 12 },
            Record(other, destination),
        ])
        let entry = try Ledgers.only(day)
        #expect(entry.place.site == site)
        #expect(entry.destination == destination)
        #expect(entry.kept == nil)
        #expect(entry.connections == .exact(3))
        #expect(entry.bytes == LedgerBytes(sent: .exact(300), received: .exact(600)))
        #expect(entry.users.named.map(\.connections).sorted() == [1, 2])
    }

    /// A program that is not known to be a browser never stands with those that are, in either order.
    @Test func `a program that could not be told from a browser is not counted with the browsers`() throws {
        let records = [Record(browser, .ofBrowser), Record(app, .notKept)]
        for records in [records, records.reversed()] {
            let day = try Ledgers.day(of: records)
            #expect(day.entries.map(\.place.site) == [.browsers, .notKept])
            #expect(day.entries.map { $0.users.named.map(\.subject.id) } == [[browser.id], [app.id]])
        }
    }

    /// Sight keeps no place of either, for the same reason, so a list by place says it of both at once.
    @Test func `a session treated as a browser stands with the browsers`() throws {
        let session = try Actors.agent(ActorID(), session: SessionID())
        let day = try Ledgers.day(of: [Record(browser, .ofBrowser), Record(session, .ofBrowsersSession)])
        let entry = try Ledgers.only(day)
        #expect(entry.place.site == .browsers && entry.destination == .ofBrowser && entry.kept == nil)
        #expect(Set(entry.users.named.map(\.subject.id)) == [browser.id, session.id])
    }

    /// A later answer still says who made the connection: it is then the browsers', or no longer is, and counted once.
    @Test(arguments: [(Destination.notKept, Destination.ofBrowser), (.ofBrowser, .notKept)])
    func `a connection stands where its latest record says`(_ first: Destination, _ last: Destination) throws {
        let record = Record(app, first).open(at: 12)
        let later = record.open(at: 14).with { $0.destination = last }
        for calls in try [[[record.input, later.input]], [[record.input], [later.input]]] {
            var ledger = DestinationLedger(start: Clock.start)
            for call in calls {
                ledger.apply(call)
            }
            let entry = try Ledgers.only(ledger.day)
            #expect(entry.destination == last && entry.connections == .exact(1))
        }
    }

    /// A connection recorded with its destination and then without it, as when a program is found to be a browser: the
    /// ledger is what it would be had the destination never been given, in every value it gives and in what it keeps.
    @Test func `a connection that is no longer kept leaves nothing of where it went`() throws {
        let known = try Record(browser, Places.host("news.example")).with {
            $0.firstContact = try? Record.contact(forActor: .known(true), forMac: .known(true))
            $0.verdict = .note
        }
        let hidden = known.with {
            $0.destination = .ofBrowser
            $0.firstContact = nil
        }
        let elsewhere = try Record(app, Places.host("news.example"))
        var ledger = DestinationLedger(start: Clock.start)
        try ledger.apply([known.open(at: 12).input, elsewhere.input])
        #expect(ledger.day.entries.count == 1)
        for last in [hidden.open(at: 14), hidden] {
            try ledger.apply([last.input])
            let never = try Ledgers.day(of: [hidden.open(at: 12), last, elsewhere])
            #expect(ledger.day == never)
        }
        // Nor in what it keeps: the places it has are the other program's and the one that stands for the browsers'.
        #expect(ledger.followed.isEmpty)
        let kept = try LedgerPlace(Places.host("news.example"), account: .person)
        #expect(Set(ledger.ended.listed.map(\.place)) == [LedgerPlace(.ofBrowser, account: .person), kept])
        #expect(ledger.ended.listed.first { $0.place == kept }?.tally.connections == 1)
    }

    @Test func `where a browser was while its record named it is gone from an open connection too`() throws {
        let known = try Record(browser, Places.service("svc-a", host: "api.a.example")).open(at: 12)
        for destination in [Destination.ofBrowser, .notKept] {
            let hidden = known.open(at: 14).with { $0.destination = destination }
            var ledger = DestinationLedger(start: Clock.start)
            try ledger.apply([known.input, hidden.input])
            let followed = try #require(ledger.followed[known.id])
            #expect(followed.host == nil && followed.remote == nil)
            #expect(followed.destination == destination)
            #expect(ledger.ended.listed.isEmpty)
        }
    }

    // MARK: Another account

    @Test func `another account's connections are an entry of their own, to the same address too`() throws {
        let address = try Places.address(.ipv4(203, 0, 113, 1))
        let actor = ActorID()
        let person = try Actors.app("app-a", actor)
        let day = try Ledgers.day(of: [
            Record(person, address), Record(Actors.otherAccount(actor), address),
            Record(Actors.otherAccount(), address).with { $0.verdict = .stop },
        ])
        #expect(day.entries.map(\.account) == [.person, .another])
        #expect(day.entries.map(\.connections.number) == [1, 2])
        #expect(day.entries.map(\.decisions.withoutHold.stopped) == [0, 1])
    }

    @Test func `another account's entry names no site and no user, and counts its connections`() throws {
        let address = try Places.address(.ipv4(203, 0, 113, 1))
        let entry = try Ledgers.only(Ledgers.day(of: [Record(Actors.otherAccount(), address)]))
        #expect(entry.users == LedgerUsers(named: [], leftOut: 1))
        #expect(entry.kept?.hosts.named.isEmpty == true)
        #expect(entry.kept?.hosts.notNamed.named.map(\.endpoint.port) == [443])
    }

    @Test func `another account's connection that is not kept is not counted with the person's`() throws {
        let day = try Ledgers.day(of: [Record(browser, .notKept), Record(Actors.otherAccount(), .notKept)])
        #expect(day.entries.map(\.account) == [.person, .another])
        #expect(day.entries.allSatisfy { $0.kept == nil && $0.connections == .exact(1) })
    }

    /// Of another account's programs nothing is said, so not that one is a browser either.
    @Test(arguments: [[Destination.ofBrowser], [.ofBrowser, .notKept], [.notKept, .ofBrowser]])
    func `another account's browser is one of its connections that are not kept`(
        _ destinations: [Destination]
    ) throws {
        let another = try Actors.otherAccount()
        let entry = try Ledgers.only(Ledgers.day(of: destinations.map { Record(another, $0) }))
        #expect(entry.place.site == .notKept && entry.destination == .notKept)
        #expect(entry.connections == .exact(destinations.count))
        #expect(LedgerPlace(.ofBrowser, account: .another) == LedgerPlace(.notKept, account: .another))
    }
}
