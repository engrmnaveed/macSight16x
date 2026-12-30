// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// Made-up days, played into two stores: into one as the pipeline would, with answers that are provisional at first and
/// a browser met late, and into the other as if every final answer had been known at once and the browser's far ends
/// never handed over. What is stored for everyone else must be the same (store.md §15.7 and §15.8).
struct FlowStoreWorldTests {
    /// Who a connection may be from. The browser is the last.
    private enum Who: Int, CaseIterable {
        case program, terminal, mail, agent, otherAgent, browser

        func attribution(_ process: FlowProcess, _ joinFlags: JoinFlags) throws -> FlowAttribution {
            switch self {
            case .program:
                try Made.attribution(
                    of: .program(path: ObservedString("/opt/agent/bin/agent")),
                    process: process,
                    joinFlags: joinFlags
                )
            case .terminal: try Made.app("/Applications/Terminal.app", process: process, joinFlags: joinFlags)
            case .mail: try Made.app("/Applications/Mail.app", process: process, joinFlags: joinFlags)
            case .agent: try Made.agent(Made.root(4001), process: process, joinFlags: joinFlags)
            case .otherAgent:
                try Made.agent(Made.root(4002, agent: "other-agent"), process: process, joinFlags: joinFlags)
            case .browser: try Made.app("/Applications/Browser.app", process: process, joinFlags: joinFlags)
            }
        }
    }

    private struct Connection {
        let number: UInt8
        let place: UInt8
        let firstSeen: Double
        /// Who it was given to when it was opened, and who it is from. The same for an answer that was final at once.
        let given: Who
        let final: Who

        func flow(_ who: Who, _ joinFlags: JoinFlags = []) throws -> MadeFlow {
            var flow = try MadeFlow.seen(number, at: firstSeen, to: place, who.attribution(
                Made.process(5000 + Int32(number)),
                joinFlags
            ))
            flow.lastSeen = firstSeen
            return flow
        }

        /// It, seen again.
        func flow(_ who: Who, _ sight: Sight) throws -> MadeFlow {
            var flow = try flow(who)
            flow.lastSeen = sight.second
            flow.end = sight.isLast
                ? try FlowEnd(time: Made.time(sight.second), isExact: false, isInsideGap: false) : nil
            return flow
        }
    }

    /// A connection seen again, for the last time or not.
    private struct Sight {
        let second: Double
        let isLast: Bool
    }

    private enum Step {
        case open(Connection)
        case see(Connection, Sight)
        case revise(Connection)

        /// The number of the connection it revises.
        var revised: UInt8? {
            guard case let .revise(connection) = self else { return nil }
            return connection.number
        }
    }

    /// How the browser's far ends come to be missing from the first store.
    enum Ending: CaseIterable, CustomTestStringConvertible {
        case neverKept, scrubbedLater

        var testDescription: String {
            self == .neverKept ? "never kept" : "scrubbed later"
        }
    }

    /// A day's steps: connections opened in turn, each seen again and revised at some later moment.
    private static func day(isOrdered: Bool, _ random: inout SeededGenerator) -> [Step] {
        var steps: [Step] = []
        var waiting: [Step] = []
        for number in 1 ... UInt8(40) {
            let given = Who.allCases.randomElement(using: &random) ?? .mail
            let isFinal = Bool.random(using: &random)
            let final = isFinal ? given : Who.allCases.randomElement(using: &random) ?? .mail
            // Two at a time are first seen at one look; out of order, a connection may come long after its look.
            let look = Double(number / 2) * 10 + 100
            let connection = Connection(
                number: number,
                place: UInt8.random(in: 1 ... 5, using: &random),
                firstSeen: isOrdered ? look : look - Double(Int.random(in: 0 ... 6, using: &random) * 10),
                given: given,
                final: final
            )
            steps.append(.open(connection))
            if Bool.random(using: &random) {
                let second = look + Double(Int.random(in: 1 ... 50, using: &random))
                waiting.append(.see(connection, Sight(second: second, isLast: Bool.random(using: &random))))
            }
            if given != final || Bool.random(using: &random) {
                waiting.append(.revise(connection))
            }
            while !waiting.isEmpty, Int.random(in: 0 ..< 3, using: &random) > 0 {
                steps.append(waiting.remove(at: Int.random(in: 0 ..< waiting.count, using: &random)))
            }
        }
        return steps + waiting
    }

    /// The steps as the pipeline may take them: once a connection is over it is revised only to a browser, and only
    /// where that takes its far end back. Any other revision comes first.
    private static func inOrder(_ steps: [Step], _ ending: Ending) -> [Step] {
        let revised = Set(steps.compactMap(\.revised))
        var done: Set<UInt8> = []
        var late: [UInt8: Step] = [:]
        return steps.flatMap { step -> [Step] in
            switch step {
            case let .see(connection, sight) where sight.isLast && revised.contains(connection.number):
                let takesBack = ending == .neverKept && connection.final == .browser
                guard !takesBack, !done.contains(connection.number) else { return [step] }
                late[connection.number] = step
                return []
            case let .revise(connection):
                done.insert(connection.number)
                return [step] + [late[connection.number]].compactMap(\.self)
            case .open, .see:
                return [step]
            }
        }
    }

    private static func played(
        _ steps: [Step],
        _ ending: Ending,
        _ random: inout SeededGenerator
    ) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let revised = Set(steps.compactMap(\.revised))
        var isKept: [UInt8: Bool] = [:]
        var batch: [FlowChange] = []
        for step in inOrder(steps, ending) {
            switch step {
            case let .open(connection):
                let flow = try connection.flow(
                    connection.given,
                    revised.contains(connection.number) ? .provisional : []
                )
                let keeps = ending == .scrubbedLater || connection.given != .browser
                isKept[connection.number] = keeps
                try batch.append(flow.opened(fixture.looks, farEndNotKept: !keeps))
            case let .see(connection, sight):
                let flow = try connection.flow(connection.given, sight)
                try batch.append(flow.updated(farEndNotKept: isKept[connection.number] == false))
            case let .revise(connection):
                let keeps = ending == .scrubbedLater || connection.final != .browser
                isKept[connection.number] = keeps && isKept[connection.number] == true
                let final = try connection.flow(connection.final, .revised).attribution
                try batch.append(connection.flow(connection.given).revised(final, keepsFarEnd: keeps))
            }
            if Int.random(in: 0 ..< 4, using: &random) == 0 {
                try await fixture.store.write(FlowBatch(changes: batch))
                batch = []
            }
        }
        try await fixture.store.write(FlowBatch(changes: batch))
        if ending == .scrubbedLater {
            try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Browser.app")])
        }
        return fixture
    }

    /// The same day with nothing to correct. A connection first given to the browser and then to someone else keeps no
    /// far end where the browser's are never kept.
    private static func known(_ steps: [Step], _ ending: Ending) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        func isLost(_ connection: Connection) -> Bool {
            connection.final == .browser || (ending == .neverKept && connection.given == .browser)
        }
        try await fixture.store.write(FlowBatch(changes: steps.compactMap { step in
            switch step {
            case let .open(connection):
                try connection.flow(connection.final).opened(fixture.looks, farEndNotKept: isLost(connection))
            case let .see(connection, sight):
                try connection.flow(connection.final, sight).updated(farEndNotKept: isLost(connection))
            case .revise: nil
            }
        }))
        return fixture
    }

    // MARK: - What is compared

    /// Everything stored about places but the rows' own numbers.
    private static func places(_ fixture: FlowStoreFixture) async throws -> [String: [[String]]] {
        try await [
            "contacts": fixture.rows("""
            SELECT hex(actor.key), hex(destination.key), contact.first_seen, contact.last_seen
            FROM contact JOIN actor ON actor.id = contact.actor JOIN destination ON destination.id = contact.destination
            ORDER BY 1, 2
            """),
            "destinations": fixture.rows("SELECT hex(key), first_seen, last_seen FROM destination ORDER BY key"),
            "far ends": fixture.rows("""
            SELECT hex(connection), hex(remote_address), hex(local_address), local_port, hex(destination.key)
            FROM flow JOIN destination ON destination.id = flow.destination ORDER BY 1
            """),
        ]
    }

    private static let firsts = """
    SELECT hex(connection), new_for_actor, new_for_actor_unknown, new_for_mac, new_for_mac_unknown FROM flow ORDER BY 1
    """

    @Test(.serialized, arguments: 1 ... 60, Ending.allCases)
    func `corrected answers store what answers known at once would have`(seed: UInt64, ending: Ending) async throws {
        var random = SeededGenerator(state: seed)
        let steps = Self.day(isOrdered: true, &random)
        let played = try await Self.played(steps, ending, &random)
        let known = try await Self.known(steps, ending)
        #expect(try await Self.places(played) == Self.places(known))
        #expect(try await played.rows(Self.firsts) == known.rows(Self.firsts))
        let next = try await played.rows("SELECT next_rev FROM flow_progress")
        #expect(try await next == played.rows("SELECT max(rev) + 1 FROM flow"), "every one taken is a connection's")
    }

    /// A connection may be written after one first seen later. Which of the two is the first contact may then differ,
    /// but exactly one is: for each actor at each place, and for this Mac.
    @Test(.serialized, arguments: 1 ... 60, Ending.allCases)
    func `one connection is an actor's first at a place whatever order they come in`(
        seed: UInt64,
        ending: Ending
    ) async throws {
        var random = SeededGenerator(state: seed)
        let steps = Self.day(isOrdered: false, &random)
        let played = try await Self.played(steps, ending, &random)
        #expect(try await Self.places(played) == Self.places(Self.known(steps, ending)))
        for group in ["destination, actor", "destination"] {
            let column = group == "destination" ? "new_for_mac" : "new_for_actor"
            let wrong = try await played.rows("""
            SELECT \(group), sum(\(column)) FROM flow WHERE destination > 1 GROUP BY \(group) HAVING sum(\(column)) <> 1
            """)
            #expect(wrong == [], "\(column)")
        }
    }
}
