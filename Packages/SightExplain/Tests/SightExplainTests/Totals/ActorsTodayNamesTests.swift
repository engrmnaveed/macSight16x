// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// What the Agents list counts where no source of the day can name a far end (the lead's ruling on the review of A7a):
/// addresses alone, as a session's page and the day's list of destinations do. Only a port of this Mac is then told
/// from an address, and it is no service.
struct ActorsTodayNamesTests {
    static let context = AgentsWords.context
    static let sampling = ProviderCapabilities.sampling
    static let appID = ActorID()

    static func app() throws -> Subject {
        try Actors.app("app-a", appID)
    }

    /// The day of an agent, an app and macOS as looks find it: each reached two ports of this Mac, the agent two
    /// addresses and macOS one. `told` are connections that a source that is gone had told of.
    static func today(
        _ connections: AgentSessionReading.Connections,
        and told: [BurstGrouper.Input] = []
    ) throws -> ActorsToday {
        let reached = try [(Sessions.claudeCode(), 2), (app(), 0), (Subjects.system(), 1)]
        let looked = try reached.flatMap { subject, addresses in
            try ([Places.thisMac(5432), Places.thisMac(8080)] + (0 ..< addresses).map {
                try LedgerWords.address(UInt8($0), .notCovered)
            }).map { place in
                var record = try Sessions.sampled(place, from: 0)
                record.id = ConnectionID()
                record.subject = subject
                return try record.input
            }
        }
        return ActorsToday(
            looked + told + [Marks.watermark(100)], dayStart: Clock.start, connections: connections, at: Clock.at(100)
        )
    }

    /// The lines of the agent, the app, the Apps row and macOS.
    static func words(_ today: ActorsToday) throws -> [String?] {
        let agent = try #require(today.actor(Sessions.claudeCode()))
        return try [
            Sentence.serviceTotals(agent.totals, context: context)?.text,
            Sentence.appDetail(#require(today.apps.first), context: context).text,
            Sentence.appsTotals(#require(today.appsSummary), context: context)?.text,
            Sentence.macOSTotals(#require(today.macOS), context: context)?.text,
        ]
    }

    @Test func `on a day of looks a port of this Mac is a service in no row`() throws {
        let looks = AgentSessionReading.Connections.seen(Self.sampling.coverage, areDecided: false)
        for connections in [looks, .notWatched] {
            let today = try Self.today(connections)
            let words = try Self.words(today)
            // With no figure to say the Apps row reads "Online today" as well (`AgentsPageMaker`).
            #expect(words == ["At least 2 addresses", "Online today", nil, "At least 1 address"])
            for actor in today.actors {
                #expect(actor.totals.services.value == .unknown(.notCovered))
                #expect(actor.totals.newServices.value == .unknown(.notCovered))
                // The connections are still counted: with nothing else to say, they are what is online.
                #expect(actor.connections.value == .known(actor.totals.addresses.number + 2))
            }
        }
    }

    /// The day's sources say it, whatever these connections were seen by: it was looked at until now, and is told of
    /// from now on.
    @Test func `where a source of the day can have names a port of this Mac is a service, as on the page`() throws {
        let words = try Self.words(Self.today(.seen(Record.coverage(), areDecided: true)))
        #expect(words == [
            "At least 2 services and at least 2 addresses", "At least 2 services", "At least 2 services",
            "At least 2 services and at least 1 address",
        ])
        // It is the names alone that decide it.
        var counts = Self.sampling.coverage
        counts.bytes = .exact
        #expect(try Self.words(Self.today(.seen(counts, areDecided: true))).first == "At least 2 addresses")
    }

    /// What one connection shows was known is known of its session, as on its page (`DayKnowledge`), and of the rows it
    /// is in. Of another session of that day no name was known.
    @Test func `a connection that shows a name was known is enough for the rows it is in`() throws {
        let told = try Flow.ended(Self.app(), Places.service("svc-a"), from: 1, to: 1)
        let words = try Self.words(Self.today(.seen(Self.sampling.coverage, areDecided: false), and: [told]))
        #expect(words == [
            "At least 2 addresses", "At least 3 services · sent at least 100 bytes",
            "At least 3 services · sent at least 100 bytes", "At least 1 address",
        ])
    }
}

private extension Figure<Int> {
    /// Its number, or zero where there is none.
    var number: Int {
        guard case let .known(number) = value else { return 0 }
        return number
    }
}
