// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the Agents list reads of the day, which Glance's open rows are made from too.
struct AgentsReadingTests {
    static func reading(
        _ records: [Record] = [],
        connections: AgentSessionReading.Connections = AgentsReading.knowsAll,
        treatedAsBrowsers: Set<SessionID> = []
    ) throws -> AgentsReading {
        try AgentsReading(
            inputs: records.map { try $0.input } + [Marks.watermark(3000)], dayStart: Clock.at(0),
            connectionsCountedSince: .known(Clock.at(0)), connections: connections,
            sessions: SessionsGoingOn(all: [], at: Clock.at(3000)), treatedAsBrowsers: treatedAsBrowsers,
            recognizesBots: true
        )
    }

    /// Each connection a reading holds of these sessions, in the order it was given them.
    static func connections(
        _ reading: AgentsReading, of sessions: [Subject], given records: [Record]
    ) -> [ConnectionActivity] {
        let order = records.map(\.id)
        return sessions.flatMap { reading.ledger.inputs(of: $0) }.compactMap(\.record)
            .sorted { (order.firstIndex(of: $0.id) ?? -1) < (order.firstIndex(of: $1.id) ?? -1) }
    }

    /// The places of a session's open row in Glance go by this and its page by its own reading, so one day must have
    /// one answer: whatever the sources are, with a connection that shows more than they say, and with none at all.
    @Test func `what a session's day can know is what its page has it as, by the sources and not by its rows`() throws {
        let sampling = ProviderCapabilities.sampling
        let sources: [AgentSessionReading.Connections] = [
            .seen(sampling.coverage, areDecided: sampling.canEnforce), .seen(Record.coverage(), areDecided: true),
            .seen(Record.coverage(), areDecided: false), .notWatched,
        ]
        let looked = try Sessions.sampled(LedgerWords.address(9, .notCovered), from: 100)
        for connections in sources {
            for records in try [[], [looked], [looked, Sessions.service("GitHub")]] {
                let page = try AgentSessionReadingTests.reading(records, connections: connections)
                let day = page.day(at: Clock.at(3000))
                #expect(try Self.reading(connections: connections).knowledge(of: day) == page.knowledge(of: day))
            }
        }
        let looks = try Sessions.day([looked])
        #expect(try Self.reading(connections: sources[0]).knowledge(of: looks) == .looks)
        // The rows of this day show no name, and its source can have one.
        #expect(try Self.reading(connections: sources[1]).knowledge(of: looks) == .everything)
        #expect(try Self.reading(connections: sources[0]).knowledge(of: Sessions.day([Sessions.service("GitHub")]))
            == .everything)
    }

    // MARK: A session Sight treats as a browser

    /// As the reading of its page (`AgentSessionReadingTests`): nothing here leans on the store to have cleared the
    /// session. Another session of the same agent keeps its places.
    ///
    /// The store names the session by its own number, and a connection of it can come under another number of its
    /// agent's, or under another account. No place of it is held then either: matched by who made them, those
    /// connections would keep theirs, and nothing would say so.
    @Test(arguments: ["the same", "another number", "another account"])
    func `of a session treated as a browser it holds no place, and every other one's as given`(of who: String) throws {
        let named = try Sessions.claudeCode()
        let session = try #require(named.session)
        func like(_ id: ActorID, session: SessionID, account: Subject.Account = .person) throws -> Subject {
            try Subject(
                id: id, session: session, kind: named.kind, name: named.name, basis: named.basis, account: account
            )
        }
        let browser = try like(
            who == "another number" ? ActorID() : named.id, session: session,
            account: who == "another account" ? .another : .person
        )
        let other = try like(named.id, session: SessionID())
        // Of another account no service or host is ever kept.
        let bare = try [Places.address(.ipv4(203, 0, 113, 42)), Places.thisMac(5432), .notKept]
        let places = try [Sessions.service("GitHub").destination, Places.host("files.drop.example")] + bare
        let own = who == "another account" ? bare : places
        let records = own.map { Record(browser, $0) } + places.map { Record(other, $0) }
        let given = try Self.connections(Self.reading(records), of: [browser, other], given: records)
        #expect(given.map(\.destination) == own + places)
        let reading = try Self.reading(records, treatedAsBrowsers: [session])
        let held = Self.connections(reading, of: [browser, other], given: records)
        #expect(held.prefix(own.count).allSatisfy {
            $0.destination == .notKept && $0.remote == .unknown(.notReported) && $0.firstContact == .notKnown
        })
        #expect(held.prefix(own.count).map(\.id) == given.prefix(own.count).map(\.id))
        #expect(held.dropFirst(own.count).elementsEqual(given.dropFirst(own.count)))
        #expect(reading.isTreatedAsBrowser(browser) && !reading.isTreatedAsBrowser(other))
    }

    /// So the list says how many connections it had, and nothing of how many places.
    @Test func `the day adds up such a session by its connections alone`() throws {
        let browser = try Sessions.claudeCode()
        let records = try [Sessions.service("GitHub"), Sessions.service("npm"), Sessions.record(Places.thisMac(5432))]
        let reading = try Self.reading(records, treatedAsBrowsers: [#require(browser.session)])
        let today = ActorsToday(reading.ledger, connections: reading.connections, at: Clock.at(3000))
        let totals = try #require(today.actor(browser)?.totals)
        #expect(totals.connections?.exact == 3 && totals.services.said == nil && totals.addresses.said == nil)
    }
}
