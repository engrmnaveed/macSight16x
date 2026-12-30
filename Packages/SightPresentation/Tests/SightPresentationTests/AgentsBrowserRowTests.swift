// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The Agents list's row of a session that Sight treats as a browser: it counts connections and no places, and says
/// why under the count, in the sentence that Glance's open row has (views.md §14.5, §14.9).
@Suite(.hangCeiling)
@MainActor
struct AgentsBrowserRowTests {
    nonisolated static let why = "Sight treats Claude Code as a browser and doesn't keep what it's connected to."

    /// Where the session that is treated as a browser works. The other of Claude Code's is not.
    private static let project = "acme-api"

    /// The sample day, told or only looked at, with Claude Code's program in acme-api treated as a browser or not.
    static func rows(isLooked: Bool, isBrowser: Bool) async throws -> [AgentRow] {
        let day = try isLooked ? GlanceDay.looked() : GlanceDay.reading()
        let session = try #require(AgentsDay.session(named: "Claude Code", in: project).subject.session)
        let given = day.with { $0.treatedAsBrowsers = isBrowser ? [session] : [] }
        let list = try await AgentsDay.list(AgentsDay.page(given.reading))
        return list.agents + list.possibleAgents + list.bots
    }

    @Test(arguments: [false, true])
    func `the row of a browser's session says why it counts no places`(isLooked: Bool) async throws {
        let rows = try await Self.rows(isLooked: isLooked, isBrowser: true)
        let row = try #require(rows.first { AgentsDay.project(of: $0) == Self.project })
        let totals = try #require(AgentsDay.drawn(row.totals))
        #expect(totals.contains(" connections") && !totals.contains("service") && !totals.contains("address"))
        #expect(AgentsDay.drawn(row.unkept) == Self.why && row.unkept?.spoken == Self.why)
        #expect(row.unkept?.nameCount == 1, "the agent's name is drawn as a name")
        // The reason comes right after the count, for the eye and for VoiceOver.
        let spoken = AgentsSpoken.row(row, showsScope: false).label
        #expect(spoken.contains("\(totals), \(Self.why)"))
    }

    @Test(arguments: [false, true])
    func `no other row has the line`(isLooked: Bool) async throws {
        let others = try await Self.rows(isLooked: isLooked, isBrowser: true)
            .filter { AgentsDay.project(of: $0) != Self.project }
        #expect(others.count == 4 && others.allSatisfy { $0.unkept == nil })
        let none = try await Self.rows(isLooked: isLooked, isBrowser: false)
        #expect(none.count == 5 && none.allSatisfy { $0.unkept == nil })
    }
}
