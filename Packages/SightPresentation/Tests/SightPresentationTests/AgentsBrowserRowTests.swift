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

    /// The sample day, told or only looked at, with Claude Code's program treated as a browser or not.
    static func rows(isLooked: Bool, isBrowser: Bool) async throws -> [AgentRow] {
        let day = try isLooked ? GlanceDay.looked() : GlanceDay.reading()
        let reading = try day.with(
            inputs: day.inputs, countedSince: day.connectionsCountedSince, connections: day.connections,
            treatedAsBrowsers: isBrowser ? [AgentsDay.session(named: "Claude Code").subject] : []
        )
        let list = try await AgentsDay.list(AgentsDay.page(reading))
        return list.agents + list.possibleAgents + list.bots
    }

    @Test(arguments: [false, true])
    func `the row of a browser's session says why it counts no places`(isLooked: Bool) async throws {
        let rows = try await Self.rows(isLooked: isLooked, isBrowser: true)
        let row = try #require(rows.first { AgentsDay.drawn($0.name) == "Claude Code" })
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
            .filter { AgentsDay.drawn($0.name) != "Claude Code" }
        #expect(others.count == 4 && others.allSatisfy { $0.unkept == nil })
        let none = try await Self.rows(isLooked: isLooked, isBrowser: false)
        #expect(none.count == 5 && none.allSatisfy { $0.unkept == nil })
    }
}
