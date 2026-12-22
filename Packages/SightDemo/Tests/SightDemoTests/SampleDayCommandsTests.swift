// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightDemo
import SightNet
import Testing

/// The commands Claude Code ran in the sample day (`SampleDay+Commands.swift`), against the copy guide, the session's
/// frames (B7, B8) and the usage table.
struct SampleDayCommandsTests {
    static let scenario = Day.scenario

    /// Claude Code's own process, the root of its session.
    static func root() throws -> ObservedProcess {
        let key = try #require(DemoScenarioTests.actor(named: "Claude Code")?.processes.first)
        return try #require(scenario.processes.first { $0.key == key })
    }

    /// The commands of the session, in the order they started.
    static func commands() throws -> [ObservedProcess] {
        let keys = try Set(#require(DemoScenarioTests.actor(named: "Claude Code")).processes.dropFirst())
        return scenario.processes.filter { keys.contains($0.key) }.sorted { $0.firstSeen < $1.firstSeen }
    }

    static func name(_ process: ObservedProcess) -> String {
        process.name.knownValue?.untrusted ?? "no name"
    }

    /// How long a command ran, in seconds, or `nil` while it runs.
    static func seconds(_ process: ObservedProcess) -> TimeInterval? {
        process.exit.map { $0.time.timeIntervalSince(process.firstSeen) }
    }

    @Test func `the session ran the 212 commands the guide and the frames say`() throws {
        #expect(try Self.commands().count == 212)
    }

    @Test func `every command is Claude Code's, started in its session, through Terminal, by the person`() throws {
        let root = try Self.root()
        let terminal = try #require(DemoScenarioTests.actor(named: "Terminal")?.processes.first)
        for command in try Self.commands() {
            #expect(command.parent == .known(root.key))
            #expect(command.responsible == .known(terminal))
            #expect(command.ownerUserID == .known(DemoScenario.personUserID))
            #expect(command.firstSeen > root.firstSeen && command.firstSeen <= Day.now)
            #expect(command.exit.map { $0.time > command.firstSeen && $0.time <= Day.now } ?? true)
        }
    }

    @Test func `a command says its tool's name and nothing else of it`() throws {
        // No path, folder or signature: the sample tools have none, and none is made up (hard rule 8).
        for command in try Self.commands() {
            #expect(["git", "npm", "psql", "curl", "pytest", "npx"].contains(Self.name(command)))
            #expect(command.executablePath == .unknown(.notReported))
            #expect(command.workingDirectory == .unknown(.notReported))
            #expect(command.signing == .unknown(.notReported))
        }
    }

    /// Past B8's six and the held curl, a command is git, npm or pytest, which can do their work on this Mac: the tools
    /// that exist to connect ran once each, but for the curl that was held.
    @Test func `the other commands are git, npm and pytest`() throws {
        let counts = try Dictionary(grouping: Self.commands(), by: Self.name).mapValues(\.count)
        #expect(counts == ["git": 112, "npm": 64, "pytest": 32, "curl": 2, "psql": 1, "npx": 1])
    }

    @Test(arguments: [
        (Day.at(9, 13), "git", 3.0),
        (Day.at(9, 14), "npm", 29),
        (Day.at(9, 16), "psql", 1),
        (Day.at(9, 18), "curl", 2),
        (Day.at(9, 24), "pytest", 41),
        (Day.at(9, 26), "npx", 6),
    ])
    func `the six commands B8 draws are in the day, each the first run of its tool`(
        start: Date, tool: String, seconds: TimeInterval
    ) throws {
        let first = try #require(Self.commands().first { Self.name($0) == tool })
        #expect(first.firstSeen == start)
        #expect(Self.seconds(first) == seconds)
    }

    /// B7's Commands lane draws eight stretches, each with its own density. The numbers are the 212 commands shared
    /// out by the lane's widths and spacings.
    @Test func `the commands fall as densely as B7's lane draws them`() throws {
        let edges = [
            Day.at(9, 12), Day.at(9, 17), Day.at(9, 25), Day.at(9, 27), Day.at(9, 34), Day.at(9, 39),
            Day.at(9, 40, 30), Day.at(9, 56), Day.now,
        ]
        let starts = try Self.commands().map(\.firstSeen)
        let counts = zip(edges, edges.dropFirst()).map { from, to in
            starts.count { $0 >= from && $0 < to }
        }
        #expect(counts == [41, 28, 13, 35, 10, 12, 43, 30])
    }

    @Test func `at 10:02 one command still runs, the git of the usage table, with its key`() throws {
        let running = try Self.commands().filter { $0.exit == nil }
        #expect(running.map(\.key.pid) == [47240])
        #expect(running.map(Self.name) == ["git"])

        let snapshot = SampleUsage.snapshot(for: Self.scenario)
        let used = try #require(snapshot.processes.first { $0.key.pid == 47240 })
        #expect(used.key == running.first?.key)
        #expect(used.name.knownValue?.untrusted == "git")
        // It is one of the row's four, as its session's root is.
        let row = try #require(snapshot.groups.first { $0.processes.contains(used.key) })
        #expect(try row.processes.contains(Self.root().key))
        #expect(row.processes.count == 4)
    }

    @Test func `no command that has exited is in the usage table, by its key or its number`() throws {
        let numbers = Set(SampleUsage.apps.flatMap(\.processes).map(\.pid))
        for command in try Self.commands() where command.exit != nil {
            #expect(!numbers.contains(command.key.pid), "\(command.key.pid)")
        }
    }

    @Test func `process numbers are each used once and grow with the session's time`() throws {
        let all = Self.scenario.processes.map(\.key.pid)
        #expect(Set(all).count == all.count)
        let session = try [Self.root()] + Self.commands()
        #expect(zip(session, session.dropFirst()).allSatisfy { $0.key.pid < $1.key.pid })
        #expect(zip(session, session.dropFirst()).allSatisfy { $0.firstSeen < $1.firstSeen })
    }

    /// Each connection a command made, with the command, in the order they started.
    static func connected() throws -> [(command: ObservedProcess, connection: ObservedConnection)] {
        let commands = try Dictionary(uniqueKeysWithValues: Self.commands().map { ($0.key, $0) })
        return scenario.connections.compactMap { connection in
            guard case let .known(key) = connection.process, let command = commands[key] else { return nil }
            return (command, connection)
        }.sorted { $0.connection.firstSeen < $1.connection.firstSeen }
    }

    /// B8's commands reached what it says they did, but for pytest, which reached nothing, and the held curl is B7's.
    /// No other command did.
    @Test func `the commands that made connections are B8's and the held curl, each to one service`() throws {
        let connected = try Dictionary(grouping: Self.connected(), by: \.command.key.pid)
        let services = try connected.mapValues { made in
            let reached = Set(made.map { Self.scenario.destination(of: $0.connection.id)?.service })
            try #require(reached.count == 1)
            return "\(Self.name(made[0].command)) \(reached.first.flatMap(\.self) ?? "not named"), \(made.count)"
        }
        #expect(services == [
            47104: "git GitHub, 1",
            47126: "npm npm, 41",
            47160: "psql Postgres on this Mac, 1",
            47252: "curl Acme staging, 1",
            48020: "npx Toolchain telemetry, 1",
            48213: "curl not named, 1",
        ])
    }

    @Test func `a command's connections start after it does and end by the time it ends`() throws {
        for (command, connection) in try Self.connected() {
            let (started, ended) = try (connection.firstSeen, #require(connection.end?.time))
            #expect(started >= command.firstSeen, "\(Self.name(command))")
            #expect(try ended <= #require(command.exit?.time), "\(Self.name(command))")
        }
    }

    /// Claude Code's own process makes no connection to a command's service at the second the command starts, which
    /// would read as the command's, seen and given to the wrong program.
    @Test func `no connection of Claude Code's own starts as one of B8's commands does`() throws {
        let root = try Self.root()
        let own = Self.scenario.connections.filter { $0.process == .known(root.key) }
        for command in try Self.connected().map(\.command) {
            let service = Self.scenario.connections.first { $0.process == .known(command.key) }
                .flatMap { Self.scenario.destination(of: $0.id)?.id }
            let same = own.filter { $0.firstSeen == command.firstSeen }
                .compactMap { Self.scenario.destination(of: $0.id)?.id }
            #expect(!same.contains { $0 == service }, "\(Self.name(command))")
        }
    }
}
