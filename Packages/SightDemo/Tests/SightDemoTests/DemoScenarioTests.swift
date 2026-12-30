// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightNet
import Testing

/// The fixtures against the sample data in `docs/design/copy-guide.md` §8.
struct DemoScenarioTests {
    static let scenario = Day.scenario

    // MARK: - Actors today

    @Test func `the actors match the copy guide's actors table`() throws {
        let rows = try CopyGuide.table(after: "**Actors today:**")
        #expect(rows.count == 8)
        var listed: [DemoActor] = []
        for row in rows {
            try #require(row.count == 9, "Actors table row has \(row.count) cells")
            let actors = try row[0].components(separatedBy: ", ").map { name in
                let project = row[3] == "—" ? nil : row[3]
                return try #require(Self.actor(named: name, in: project), "No fixture actor named \(name)")
            }
            let derived = Self.row(for: actors)
            #expect(derived == row, "Fixtures give \(derived) for the guide's \(row)")
            listed += actors
        }
        // Terminal, which made no connection, is the one that the guide leaves out.
        #expect(Set(Self.scenario.actors).subtracting(listed).map(\.name.untrusted) == ["Terminal"])
        #expect(Set(listed).count == listed.count)
    }

    /// The nine cells of the actors table, worked out from the fixtures as a screen would: what stands for the
    /// destinations that are not kept is no service, and what its connections moved is counted with the rest.
    static func row(for actors: [DemoActor]) -> [String] {
        let tracked = actors.count == 1 && [.agent, .bot].contains(actors[0].kind)
        let connections = actors.flatMap { Self.connections(of: $0) }
        let destinations = Set(
            connections.compactMap { scenario.destination(of: $0.id) }.filter { $0.category != .notKept }.map(\.id)
        )
        let sent = connections.reduce(Int64(0)) { $0 + Int64(Self.bytes($1).sent) }
        let received = connections.reduce(Int64(0)) { $0 + Int64(Self.bytes($1).received) }
        return [
            actors.map(\.name.untrusted).joined(separator: ", "),
            Self.kindText(actors),
            tracked ? Self.activityText(actors[0].activity) : "—",
            actors.count == 1 ? actors[0].project?.untrusted ?? "—" : "—",
            tracked && actors[0].kind == .agent ? Self.activeSince(actors[0]) : "—",
            "\(destinations.count)",
            tracked ? "\(destinations.count { id in scenario.destinations.first { $0.id == id }?.isNewToday == true })"
                : "—",
            Day.formatter.byteSize(sent),
            Day.formatter.byteSize(received),
        ]
    }

    static func kindText(_ actors: [DemoActor]) -> String {
        switch actors.map(\.kind) {
        case [.agent]: "Agent"
        case [.bot]: "Bot"
        case [.system]: "System"
        case [.possibleAgent]: "Possible agent"
        case [.app] where hasOwnAgent(actors[0]): "App with an agent inside"
        case let kinds where kinds.allSatisfy { $0 == .app }: "Apps"
        default: "Mixed"
        }
    }

    /// Whether the bundled registry has an entry of this name for an app with an agent of its own.
    static func hasOwnAgent(_ actor: DemoActor) -> Bool {
        Bundled.registry?.entries.contains { $0.name == actor.name && $0.hasOwnAgent } == true
    }

    static func activityText(_ activity: DemoActor.Activity) -> String {
        switch activity {
        case .working: "Working"
        case let .idle(since): "Idle " + Day.formatter.duration(.seconds(Day.now.timeIntervalSince(since)))
        case let .alwaysOn(since): "Always on · " + Day.formatter.duration(.seconds(Day.now.timeIntervalSince(since)))
        case .notTracked: "—"
        }
    }

    static func activeSince(_ actor: DemoActor) -> String {
        guard let root = actor.processes.first else { return "no process" }
        return Day.clockText(root.startDate)
    }

    @Test func `each actor's state agrees with its connections and processes`() throws {
        for actor in Self.scenario.actors {
            let connections = Self.connections(of: actor)
            let open = connections.filter { $0.end == nil }
            let root = try #require(actor.processes.first, "\(actor.name.untrusted) has no process")
            switch actor.activity {
            case .working:
                #expect(!open.isEmpty, "\(actor.name.untrusted) is working with nothing open")
            case let .idle(since):
                #expect(open.isEmpty)
                #expect(connections.compactMap(\.end?.time).max() == since)
            case let .alwaysOn(since):
                #expect(root.startDate == since)
            case .notTracked:
                #expect([.app, .system, .possibleAgent].contains(actor.kind))
            }
        }
    }

    // MARK: - Claude Code's services

    @Test func `the services of Claude Code match the copy guide's services table`() throws {
        let rows = try CopyGuide.table(after: "**Claude Code's services in this session:**")
        #expect(rows.count == 8)
        let claudeCode = try #require(Self.actor(named: "Claude Code"))
        let session = Self.connections(of: claudeCode)
        var listed: Set<DestinationID> = []

        for row in rows {
            try #require(row.count == 4, "Services table row has \(row.count) cells")
            let destination = try #require(
                Self.scenario.destinations.first {
                    $0.service == row[0] || (row[0] == "Not recognized" && $0.category == .unrecognized)
                },
                "No fixture destination for \(row[0])"
            )
            listed.insert(destination.id)
            #expect(Self.categoryText(destination.category) == row[1])

            let reached = session.filter { Self.scenario.destination(of: $0.id)?.id == destination.id }
            #expect(!reached.isEmpty, "Claude Code never reaches \(row[0])")
            let shown = Set(reached.map(Self.hostText))
            let expected = Set(row[2].components(separatedBy: ", "))
            #expect(shown == expected, "\(row[0]): fixtures reach \(shown), the guide lists \(expected)")
            #expect(destination.isNewToday == row[3].hasPrefix("New"))
        }

        // The actors table counts 14 services; the services table lists 8 (B8: "8 of 14 services · the other 6
        // are in scope"). The other six are sample services the guide does not name.
        let unlisted = Set(session.compactMap { Self.scenario.destination(of: $0.id) })
            .filter { !listed.contains($0.id) }
        #expect(unlisted.count == 6)
        #expect(unlisted.allSatisfy { $0.category == .unnamed && !$0.isNewToday })
    }

    static func categoryText(_ category: DemoDestination.Category) -> String {
        switch category {
        case .modelProvider: "Model provider"
        case .codeHosting: "Code hosting"
        case .packageRegistry: "Package registry"
        case .yourOwnService: "Your own service"
        case .thisMacOnly: "This Mac only"
        case .analytics: "Analytics"
        case .messaging: "Messaging"
        case .unrecognized: "Unrecognized"
        case .unnamed: "Unnamed sample"
        case .notKept: "Not kept"
        }
    }

    /// The host column: the name when the connection has one, otherwise the address and port.
    static func hostText(_ connection: ObservedConnection) -> String {
        if case let .known(host) = connection.hostName {
            return host.name.untrusted
        }
        guard case let .known(remote) = connection.remote else { return "no address" }
        return remote.address.octets.map(String.init).joined(separator: ".") + ":\(remote.port)"
    }

    // MARK: - Timeline and the hold

    @Test func `the timeline's connections are in the fixtures`() throws {
        // "10:01 Claude Code is talking to Anthropic."
        let anthropic = try Self.connections(of: "Claude Code", to: "Anthropic", startingAt: Day.at(10, 1))
        #expect(anthropic.contains { $0.end == nil })

        // "09:58 Cursor received 4.1 MB from GitHub."
        let download = try Self.connections(of: "Cursor", to: "GitHub", startingAt: Day.at(9, 58))
        #expect(download.map { Day.formatter.byteSize(Int64(Self.bytes($0).received)) } == ["4.1 MB"])

        // "09:31 Claude Code sent 2.1 MB to GitHub."
        let upload = try Self.connections(of: "Claude Code", to: "GitHub", startingAt: Day.at(9, 31))
        #expect(upload.map { Day.formatter.byteSize(Int64(Self.bytes($0).sent)) } == ["2.1 MB"])

        // "09:26 New: a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time."
        let telemetry = try Self.connections(of: "Claude Code", to: "Toolchain telemetry", startingAt: Day.at(9, 26))
        #expect(telemetry.map(Self.hostText) == ["telemetry.toolchain.example"])
        #expect(telemetry.map(Self.processName) == ["npx"])
        #expect(Self.firstContact(with: "Toolchain telemetry") == telemetry.first?.firstSeen)

        // "09:14 Claude Code downloaded 38 MB from npm."
        let packages = try Self.connections(of: "Claude Code", to: "npm", startingAt: Day.at(9, 14))
        #expect(!packages.isEmpty)

        // "03:10 OpenClaw talked to Gmail and Telegram."
        #expect(try Self.connections(of: "OpenClaw", to: "Gmail", startingAt: Day.at(3, 10)).count == 1)
        #expect(try Self.connections(of: "OpenClaw", to: "Telegram", startingAt: Day.at(3, 10)).count == 2)
    }

    @Test func `the timeline's starts are in the fixtures`() throws {
        // "09:12 Claude Code started working in acme-api." and "08:47 Claude Code started working in storefront-web."
        for (project, start) in [("acme-api", Day.at(9, 12)), ("storefront-web", Day.at(8, 47))] {
            let actor = try #require(Self.actor(named: "Claude Code", in: project))
            #expect(actor.processes.first?.startDate == start)
        }
    }

    /// The owner's decision of 30 December 2026 (M2-41): Cursor is an app, and the session in storefront-web runs
    /// inside it, so Cursor started it and was there before it.
    @Test func `the session in storefront-web was started by Cursor, which is an app`() throws {
        let cursor = try #require(Self.actor(named: "Cursor"))
        #expect(cursor.kind == .app && cursor.project == nil && cursor.activity == .notTracked)
        let app = try #require(cursor.processes.first)
        let session = try #require(Self.actor(named: "Claude Code", in: "storefront-web"))
        let root = try #require(Self.scenario.processes.first { $0.key == session.processes.first })
        #expect(root.parent == .known(app) && root.responsible == .known(app))
        #expect(app.startDate < root.firstSeen)
        #expect(session.id == Self.actor(named: "Claude Code", in: "acme-api")?.id)
    }

    @Test func `the held upload is in the fixtures`() throws {
        // "Held: Claude Code tried to send 1.2 MB to files.drop.example." Who: Claude Code · acme-api · through
        // curl. Sight held it and the person kept it stopped, so nothing was sent.
        let held = try Self.connections(of: "Claude Code", to: nil, startingAt: Day.at(9, 40))
        #expect(held.count == 1)
        let connection = try #require(held.first)
        #expect(Self.hostText(connection) == "files.drop.example")
        #expect(Self.processName(connection) == "curl")
        #expect(Self.bytes(connection) == ByteCounts(sent: 0, received: 0))
        #expect(connection.end?.isExact == true)

        // "Not recognized. No app on this Mac other than a browser has contacted it before."
        let destination = try #require(Self.scenario.destination(of: connection.id))
        #expect(destination.category == .unrecognized)
        #expect(destination.isNewToday)
        #expect(Self.firstContact(with: nil) == connection.firstSeen)
    }

    // MARK: - Shape of the fixtures

    @Test func `every process and connection belongs to an actor, and every connection has a destination`() {
        for process in Self.scenario.processes {
            #expect(Self.scenario.actor(of: process.key) != nil)
        }
        for connection in Self.scenario.connections {
            guard case let .known(key) = connection.process else {
                Issue.record("A sample connection has no process")
                continue
            }
            #expect(Self.scenario.actor(of: key) != nil)
            #expect(Self.scenario.destination(of: connection.id) != nil)
        }
    }

    @Test func `the day runs from midnight to now and nothing happens after now`() {
        #expect(Day.clockText(Self.scenario.dayStart) == "00:00")
        #expect(Day.clockText(Self.scenario.now) == "10:02")
        for connection in Self.scenario.connections {
            #expect(connection.firstSeen >= Self.scenario.dayStart)
            #expect(connection.lastSeen <= Self.scenario.now)
            #expect(connection.end.map { $0.time <= Self.scenario.now } ?? true)
        }
        for process in Self.scenario.processes {
            #expect(process.firstSeen <= Self.scenario.now)
            #expect(process.exit.map { $0.time <= Self.scenario.now } ?? true)
        }
    }

    /// The Now page has five lines since the last look (B1), and the held upload is not one of them: it was answered
    /// before that.
    @Test func `the last look is after the hold was answered, and more began since than the Now page shows`() throws {
        #expect(Day.clockText(Self.scenario.lastLook) == "09:43")
        let held = try #require(Self.connections(of: "Claude Code", to: nil, startingAt: Day.at(9, 40)).first)
        #expect(try #require(held.end).time < Self.scenario.lastLook)
        #expect(Self.scenario.connections.count { $0.firstSeen > Self.scenario.lastLook } > 5)
    }

    @Test func `this Mac's address is the one in the packet list sample`() {
        let local = Set(Self.scenario.connections.compactMap { connection -> [UInt8]? in
            guard case let .known(endpoint) = connection.local else { return nil }
            return endpoint.address.octets
        })
        #expect(local == [[192, 168, 1, 24], [127, 0, 0, 1]])
    }
}

// MARK: - Helpers

extension DemoScenarioTests {
    /// An actor by its name, in the session that works in a project where one is given. With none it is the first of
    /// its name: Claude Code in acme-api.
    static func actor(named name: String, in project: String? = nil) -> DemoActor? {
        scenario.actors.first { $0.name.untrusted == name && (project == nil || $0.project?.untrusted == project) }
    }

    /// What the tests call an actor in one session: its name, and where it works, "Claude Code in acme-api".
    static func label(_ actor: DemoActor) -> String {
        actor.project.map { "\(actor.name.untrusted) in \($0.untrusted)" } ?? actor.name.untrusted
    }

    static func connections(of actor: DemoActor) -> [ObservedConnection] {
        let processes = Set(actor.processes)
        return scenario.connections.filter { connection in
            guard case let .known(key) = connection.process else { return false }
            return processes.contains(key)
        }
    }

    /// The actor's connections to a service that started in the given minute. A `nil` service is the
    /// destination the guide calls "Not recognized".
    static func connections(
        of name: String,
        to service: String?,
        startingAt minute: Date
    ) throws -> [ObservedConnection] {
        let actor = try #require(actor(named: name))
        return connections(of: actor).filter { connection in
            Self.reaches(connection, service)
                && connection.firstSeen >= minute
                && connection.firstSeen < minute.addingTimeInterval(60)
        }
    }

    /// The first time any process on the sample Mac reached the service, among the destinations that are kept.
    static func firstContact(with service: String?) -> Date? {
        scenario.connections
            .filter { Self.reaches($0, service) }
            .map(\.firstSeen)
            .min()
    }

    /// Whether a connection went to the service. What stands for the destinations that are not kept has no service
    /// either, and is never the one the guide calls "Not recognized".
    static func reaches(_ connection: ObservedConnection, _ service: String?) -> Bool {
        guard let destination = scenario.destination(of: connection.id) else { return false }
        return destination.category != .notKept && destination.service == service
    }

    static func bytes(_ connection: ObservedConnection) -> ByteCounts {
        guard case let .known(bytes) = connection.bytes else { return ByteCounts(sent: .max, received: .max) }
        return bytes
    }

    static func processName(_ connection: ObservedConnection) -> String {
        guard case let .known(key) = connection.process,
              let process = scenario.processes.first(where: { $0.key == key }),
              case let .known(name) = process.name
        else { return "no name" }
        return name.untrusted
    }
}
