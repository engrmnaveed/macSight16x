// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightDemo
import SightExplain
import SightNet
import Testing

/// What the sample day's actors have and offer (`SampleDay+Access.swift`), against the copy guide's access ledger (§8).
struct SampleDayAccessTests {
    /// The items of a line of the access ledger, without its backticks.
    static func items(after label: String) throws -> [String] {
        try CopyGuide.line(after: label)
            .replacingOccurrences(of: "`", with: "")
            .components(separatedBy: " · ")
    }

    // MARK: Listeners

    /// A listener as the guide's Exposure line writes it.
    static func text(_ listener: SampleListener) -> String {
        let reach = switch listener.reach {
        case .thisMacOnly: "this Mac only"
        case .anyDeviceOnYourNetwork: "any device on your network"
        }
        // The guide gives Postgres's port in the services table, and calls Cursor's listener its dev server.
        return switch listener.name {
        case "Postgres": "Postgres, \(reach)"
        case "Cursor": "a dev server from Cursor on port \(listener.port), \(reach)"
        default: "\(listener.name) on port \(listener.port), \(reach)"
        }
    }

    @Test func `the listeners are the guide's three, in its order`() throws {
        #expect(try SampleDay.listeners.map(Self.text) == Self.items(after: "- Exposure (3):"))
        #expect(SampleDay.listeners.count == 3)
    }

    @Test func `the database listens where Claude Code reaches it`() throws {
        let postgres = try #require(SampleDay.listeners.first { $0.name == "Postgres" })
        let reached = SampleDay.traffic.filter { $0.service == .postgres }
        #expect(!reached.isEmpty)
        #expect(reached.allSatisfy { $0.remote == Endpoint(address: .ipv4(127, 0, 0, 1), port: postgres.port) })
        let services = try CopyGuide.table(after: "**Claude Code's services in this session:**")
        let row = try #require(services.first { $0[0] == "Postgres on this Mac" })
        #expect(row[2] == "127.0.0.1:\(postgres.port)")
    }

    @Test func `a listener is an actor of the day, but for Postgres`() {
        let actors = Set(SampleDay.actorRows.map(\.name))
        #expect(SampleDay.listeners.filter { !actors.contains($0.name) }.map(\.name) == ["Postgres"])
    }

    // MARK: Connected tools

    @Test func `the connected tools are the guide's six, by actor and in its order`() throws {
        let guide = try Self.items(after: "- Connected tools (6):").flatMap { item -> [String] in
            let parts = item.components(separatedBy: " → ")
            try #require(parts.count == 2, "\(item)")
            return parts[1].components(separatedBy: ", ").map { "\(parts[0]) → \($0)" }
        }
        #expect(SampleDay.connectedTools.map { "\($0.actor) → \($0.name)" } == guide)
        #expect(guide.count == 6)
    }

    /// B8 says what Claude Code's two reach, and OpenClaw's two are named for what they reach.
    @Test func `each connected tool reaches the service of its own, and no other's`() {
        let reached = SampleDay.connectedTools.compactMap { tool in tool.reaches.map { "\(tool.name): \($0)" } }
        #expect(reached == ["github: github", "postgres-local: postgres", "Gmail: gmail", "Telegram: telegram"])
    }

    @Test func `what a connected tool reaches is a service its actor reached that day`() throws {
        for tool in SampleDay.connectedTools {
            let actor = try #require(SampleDay.actorRows.first { $0.name == tool.actor }, "\(tool.actor)")
            guard let service = tool.reaches else { continue }
            let reached = SampleDay.traffic.contains { actor.processes.contains($0.process) && $0.service == service }
            #expect(reached, "\(tool.name)")
        }
        // The day's traffic names no service for Cursor's two, so none is made up for them.
        #expect(SampleDay.connectedTools.filter { $0.reaches == nil }.map(\.name) == ["figma", "linear"])
    }
}
