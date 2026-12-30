// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The one step from a read of the day to what Glance and the Now page say of it (views.md §16.3): the numbers of the
/// rows, why nothing can be listed, and what the header of each place says. What Glance alone says has suites of its
/// own (`GlanceActorsWordingTests`, `GlanceActorsHeaderTests`).
@Suite(.hangCeiling)
@MainActor
struct ActorsDayTests {
    static func day(
        _ reading: AgentsReading,
        at moment: Date = AgentsDay.now,
        identities: AgentsIdentities = AgentsIdentities()
    ) -> ActorsDay {
        ActorsDay(reading, at: moment, identities: identities)
    }

    static func day(_ given: GivenDay, at moment: Date = AgentsDay.now) -> ActorsDay {
        day(given.reading, at: moment)
    }

    /// The status of the Now page.
    static func status(
        _ reading: GivenDay?,
        at moment: Date = AgentsDay.now,
        connectivity: NetworkConnectivity? = .connected,
        holds: StatusFacts.Holds? = nil,
        newest: Date? = nil
    ) -> GlanceStatus {
        GlanceStatus(
            reading.map { day($0, at: moment).header },
            in: .window,
            connectivity: connectivity,
            holds: holds,
            newestNotable: newest,
            now: moment,
            context: ActivityDemoTests.context
        )
    }

    // MARK: The rows

    /// The number of each row by its agent's name and project.
    static func numbers(_ day: ActorsDay, in place: StatusSentence.Place) throws -> [String: AgentRow.Identity] {
        let rows = day.rows(in: place, isOffline: false, context: ActivityDemoTests.context).rows
        return try Dictionary(uniqueKeysWithValues: rows.map { row in
            let name = [row.name.text, row.project?.reading(.styled).text].compactMap(\.self).joined(separator: ", ")
            return try (name, #require(day.number(of: row.listed)))
        })
    }

    /// A row has one number, whichever place it stands in. The Now page leaves out Codex, which is idle, and Codex has
    /// a number all the same: the next read, in which it works, has it as the row it was.
    @Test func `an agent has one number in both places, also where it has no row`() throws {
        let agents = try AgentsDay.agents()
        let first = Self.day(agents.reading(at: AgentsDay.now))
        let glance = try Self.numbers(first, in: .glance)
        let window = try Self.numbers(first, in: .window)
        let codex = "Codex, infra-scripts"
        #expect(Set(glance.keys) == ["Claude Code, acme-api", "Claude Code, storefront-web", "OpenClaw", codex])
        #expect(window == glance.filter { $0.key != codex })
        let earlier = Self.day(
            agents.reading(at: AgentsDay.at(9, 0)), at: AgentsDay.at(9, 0), identities: first.identities
        )
        #expect(try Self.numbers(earlier, in: .glance)[codex] == glance[codex])
    }

    @Test func `a number leads back to the agent it was given to, and one of no row to none`() throws {
        let day = try Self.day(GlanceDay.reading())
        for run in day.listed.runs {
            let number = try #require(day.number(of: run))
            #expect(day.run(number)?.run.subject == run.run.subject)
        }
        #expect(day.run(AgentRow.Identity(99)) == nil)
    }

    // MARK: Nothing to list

    /// Said only where every connection is told of and all of them were read: a look can miss one.
    @Test func `nothing yet is said only of a day on which Sight would have been told`() throws {
        let nobody = AgentsDay.given()
        #expect(Self.day(nobody).hasNothingYet && Self.day(nobody).notice == nil)
        #expect(try !Self.day(GlanceDay.looked(nobody)).hasNothingYet)
        #expect(!Self.day(nobody, at: AgentsDay.at(10, 17)).hasNothingYet, "read too short a way")
        #expect(try !Self.day(GlanceDay.reading()).hasNothingYet)
    }

    @Test func `connections that were never read are said to be so`() throws {
        for (reason, notice) in [(UnknownReason.notCovered, GlanceNotice.notWatched), (.notReported, .notVisibleYet)] {
            for reading in try [GlanceDay.reading(), GlanceDay.looked()] {
                #expect(Self.day(GlanceDay.reading(reading, connectionsThrough: .unknown(reason))).notice == notice)
            }
        }
    }

    // MARK: The Now page's status

    /// B1: a whole sentence, and since when nothing was new.
    @Test func `the Now page counts in a sentence and says since when nothing was new`() throws {
        let day = try GlanceDay.reading()
        #expect(Self.status(day, newest: AgentsDay.at(9, 40)) == GlanceStatus(
            sentence: "All quiet.", detail: "2 agents are working. Nothing new since 09:40."
        ))
        #expect(Self.status(day) == GlanceStatus(sentence: "All quiet.", detail: "2 agents are working."))
    }

    /// Something new can have come in a stretch in which a stream could not observe. One that was over before the last
    /// thing that was new hides nothing of the time since.
    @Test func `since when nothing was new is not said over a gap`() throws {
        let newest = AgentsDay.at(9, 40)
        for stream in StreamKind.allCases {
            for (end, isSaid) in [(AgentsDay.at(9, 35), true), (AgentsDay.at(9, 45), false)] {
                let day = try GlanceDay.reading().with { day in
                    try day.inputs.append(AgentsDay.gap(in: stream, from: AgentsDay.at(9, 30), to: end))
                }
                let status = Self.status(day, newest: newest)
                #expect(status.sentence == "All quiet.")
                #expect(status.detail?.contains("Nothing new since 09:40.") == isSaid, "\(stream), \(end)")
            }
        }
    }

    /// Where something can have been missed nothing says since when nothing was new.
    @Test func `on a day of looks, behind or with nothing read, the Now page claims no more than Glance`() throws {
        let newest = AgentsDay.at(9, 40)
        let vitals = "Vitals are live."
        #expect(try Self.status(GlanceDay.looked(), newest: newest)
            == GlanceStatus(sentence: vitals, detail: "3 agents are running."))
        #expect(try Self.status(GlanceDay.reading(), at: AgentsDay.at(10, 17), newest: newest)
            == GlanceStatus(sentence: "Sight can't tell right now if all is quiet.", detail: nil))
        #expect(Self.status(nil, newest: newest) == GlanceStatus(sentence: vitals, detail: nil))
        for reading in try [GlanceDay.reading(), GlanceDay.looked(), nil] {
            let offline = Self.status(reading, connectivity: .notConnected, newest: nil)
            #expect(offline.detail == "This Mac is offline.")
            let held = try Self.status(reading, holds: StatusFacts.Holds(count: 1, first: nil), newest: newest)
            #expect(held.sentence == "One thing needs you now.", "never a contradiction to a prompt on screen")
        }
    }
}
