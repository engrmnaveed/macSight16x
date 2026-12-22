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

    @Test func `only npx and the held curl made connections, as before the commands joined the day`() throws {
        let commands = try Dictionary(uniqueKeysWithValues: Self.commands().map { ($0.key, $0) })
        let connected = Self.scenario.connections.compactMap { connection -> ObservedProcess? in
            guard case let .known(key) = connection.process else { return nil }
            return commands[key]
        }
        #expect(connected.map(\.key.pid) == [48020, 48213])
        #expect(connected.map(Self.name) == ["npx", "curl"])
    }
}
