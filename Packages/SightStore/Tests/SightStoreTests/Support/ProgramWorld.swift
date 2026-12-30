// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// A made-up stretch of some hours or months in which a browser's programs connect among others, for macOS, for an app,
/// for another browser that somebody put programs into, and for agents, some of whose sessions are a browser's too. It
/// is played into two stores: one is told of the browsers late and clears what it has, and one was never handed a far
/// end of theirs. Nobody tells the first store's writer what it cleared.
struct ProgramWorld {
    /// Who a connection is stored for, by the actor and the program.
    fileprivate enum Who: CaseIterable {
        case system, mail, browser
        /// Another browser, whose programs a known team signs, and into which somebody put programs of their own.
        case shared
        /// Two agents, one of the registry and one the person added, each with an honest session and a browser's.
        case agent, agentsBrowser, added, addedBrowser

        func attribution(
            _ program: MadeProgram,
            _ number: UInt8,
            _ joinFlags: JoinFlags = []
        ) throws -> FlowAttribution {
            let process = try program.process(5000 + Int32(number))
            return switch self {
            case .system: try Made.attribution(of: .system, process: process, joinFlags: joinFlags)
            case .mail: try Made.app("/Applications/Mail.app", process: process, joinFlags: joinFlags)
            case .browser: try Made.app("/Applications/Browser.app", process: process, joinFlags: joinFlags)
            case .shared: try Made.app(Self.sharedApp, process: process, joinFlags: joinFlags)
            case .agent: try MadeRoot.honest.attribution(of: process, joinFlags: joinFlags)
            case .agentsBrowser: try MadeRoot.signed.attribution(of: process, joinFlags: joinFlags)
            case .added: try MadeRoot.addedHonest.attribution(of: process, joinFlags: joinFlags)
            case .addedBrowser: try MadeRoot.added.attribution(of: process, joinFlags: joinFlags)
            }
        }

        func isBrowsers(_ program: MadeProgram) -> Bool {
            switch self {
            case .system, .mail: program.isBrowsers
            case .shared: !program.isReadAsAnothers
            case .agent, .added: false
            case .browser, .agentsBrowser, .addedBrowser: true
            }
        }

        /// Whether the writer is handed no far end of what the program does for it once the browsers are named.
        func isNamedBrowsers(_ program: MadeProgram) -> Bool {
            switch self {
            case .browser, .agentsBrowser, .addedBrowser: true
            case .shared: isBrowsers(program)
            case .system, .mail, .agent, .added: false
            }
        }

        var isAgents: Bool {
            switch self {
            case .agent, .agentsBrowser, .added, .addedBrowser: true
            case .system, .mail, .browser, .shared: false
            }
        }

        static let sharedApp = "/Applications/Shared.app"
    }

    /// The list that knows one browser by where its app is, its helper, and one agent's program, by who signed them,
    /// and the other browser by where it is and who signs it.
    static let browsers = MadeProgram.browsers.union(MadeRoot.browsers).union(BrowserList(
        bundlePaths: [ObservedString(Who.sharedApp)], signer: .team("BROWSERTEAM"), signatures: []
    ))

    /// One connection, as it was opened and as it stands.
    struct Connection {
        let place: UInt8
        let isBrowsers: Bool
        let firstSeen: Double
        /// Whether its first answer was one to be settled later.
        let wasProvisional: Bool
        /// Whether it was ever stored for an agent, and whether it is one's in an honest session.
        let wasAgents, isAgents: Bool
        fileprivate let program: MadeProgram
        fileprivate let final: Who
        fileprivate var flow: MadeFlow
        fileprivate var isProvisional: Bool
    }

    /// How a world passes: some hours in which nothing grows old, or months with days in which nothing happens and the
    /// jobs delete.
    enum Pace {
        case hours, months
    }

    let late: FlowStoreFixture
    let never: FlowStoreFixture
    private let pace: Pace
    private var random: SeededGenerator
    private var now = 100.0
    private(set) var connections: [UInt8: Connection] = [:]
    private var isNamed = false

    init(seed: UInt64, pace: Pace) async throws {
        self.pace = pace
        random = SeededGenerator(state: seed)
        late = try await FlowStoreFixture.make()
        never = try await FlowStoreFixture.make()
        for fixture in [late, never] {
            try await fixture.ageContactHistory()
        }
    }

    // MARK: - Playing it

    /// Plays some steps, and then has the browser found out at last, all the jobs done and nothing left to learn.
    mutating func play(steps: Int) async throws {
        for _ in 0 ..< steps {
            try await step()
        }
        // A copy that was read is stored, so what an unread one did is known for a browser's too.
        try await open(.system, .copy)
        for number in connections.keys.sorted() {
            try await settle(number)
        }
        isNamed = true
        try await late.store.scrubFarEnds(of: Self.browsers)
        try await jobs()
    }

    private mutating func step() async throws {
        now += Double(Int.random(in: 0 ... 80, using: &random)) / 2
        switch Int.random(in: 0 ..< 100, using: &random) {
        case ..<50:
            guard let who = Who.allCases.randomElement(using: &random),
                  let program = MadeProgram.allCases.randomElement(using: &random) else { return }
            try await open(who, program)
        case ..<72:
            guard let number = connections.keys.sorted().randomElement(using: &random) else { return }
            try await seeAgain(number)
        case ..<84:
            guard let number = connections.keys.sorted().randomElement(using: &random) else { return }
            try await settle(number)
        case ..<87 where isNamed: _ = try await late.store.clearPrograms()
        case ..<89: try await nameBrowser()
        default: try await jobs()
        }
    }

    /// Names the browser while the first store is at work.
    private mutating func nameBrowser() async throws {
        guard pace == .hours || connections.count > 60 else { return }
        isNamed = true
        try await late.store.scrubFarEnds(of: Self.browsers)
    }

    private mutating func jobs() async throws {
        switch pace {
        case .hours:
            now += 900
            for fixture in [late, never] {
                try await fixture.rollOnly()
            }
        case .months:
            for _ in 0 ..< Int.random(in: 1 ... 6, using: &random) {
                // Not a whole day, so that the hour of the day changes too.
                now += 90000
                for fixture in [late, never] {
                    try await fixture.runDay(at: now)
                }
            }
        }
    }

    // MARK: - Connections

    /// Opens a connection. Its first answer may be provisional and name another actor: any, but that a far end is not
    /// cleared for an answer that then turns out to be no browser's.
    private mutating func open(_ who: Who, _ program: MadeProgram) async throws {
        let number = UInt8(connections.count + 1)
        guard number < 250 else { return }
        let isBrowsers = who.isBrowsers(program)
        let isProvisional = Bool.random(using: &random)
        let firsts = Who.allCases.filter { isBrowsers || !$0.isBrowsers(program) }
        let first = isProvisional ? firsts.randomElement(using: &random) ?? who : who
        let place = isBrowsers ? UInt8.random(in: 1 ... 7, using: &random) : UInt8.random(in: 1 ... 5, using: &random)
        let attribution = try first.attribution(program, number, isProvisional ? .provisional : [])
        let flow = try MadeFlow.seen(number, at: now, to: place, attribution)
        let isRefused = isNamed && first.isNamedBrowsers(program)
        try await late.write(flow.opened(late.looks, farEndNotKept: isRefused))
        try await never.write(flow.opened(never.looks, farEndNotKept: isBrowsers))
        connections[number] = Connection(
            place: place, isBrowsers: isBrowsers, firstSeen: now, wasProvisional: isProvisional,
            wasAgents: first.isAgents || who.isAgents, isAgents: who.isAgents && !isBrowsers, program: program,
            final: who, flow: flow, isProvisional: isProvisional
        )
    }

    /// Writes a connection again, sometimes for the last time. Both writers give the far end they were first given.
    private mutating func seeAgain(_ number: UInt8) async throws {
        guard connections[number]?.flow.end == nil else { return }
        let isLast = Bool.random(using: &random)
        if isLast {
            try await settle(number)
        }
        guard var connection = connections[number] else { return }
        connection.flow.lastSeen = now
        if isLast {
            connection.flow = try connection.flow.ended(at: now)
        }
        for fixture in [late, never] {
            try await fixture.write(connection.flow.updated())
        }
        connections[number] = connection
    }

    /// Gives a connection its final answer.
    private mutating func settle(_ number: UInt8) async throws {
        guard var connection = connections[number], connection.isProvisional else { return }
        let final = try connection.final.attribution(connection.program, number, .revised)
        let isRefused = isNamed && connection.final.isNamedBrowsers(connection.program)
        try await late.write(connection.flow.revised(final, keepsFarEnd: !isRefused))
        try await never.write(connection.flow.revised(final, keepsFarEnd: !connection.isBrowsers))
        connection.isProvisional = false
        connections[number] = connection
    }
}

// MARK: - What is compared

extension ProgramWorld {
    /// A row's values but the rows' own numbers, which differ from store to store.
    enum Table: CaseIterable {
        case contacts, destinations, farEnds, firsts, minutes, hours

        var sql: String {
            switch self {
            case .contacts: """
                SELECT actor.key_kind || hex(actor.key), hex(destination.key), contact.first_seen, contact.last_seen
                FROM contact JOIN actor ON actor.id = contact.actor
                  JOIN destination ON destination.id = contact.destination ORDER BY 1, 2
                """
            case .destinations: "SELECT hex(key), first_seen, last_seen FROM destination ORDER BY key"
            case .farEnds: """
                SELECT substr(hex(connection), 31), hex(remote_address), remote_port, hex(local_address), local_port,
                  hex(host), hex(destination.key)
                FROM flow LEFT JOIN destination ON destination.id = flow.destination ORDER BY 1
                """
            case .firsts: """
                SELECT substr(hex(connection), 31), new_for_actor, new_for_actor_unknown, new_for_mac,
                  new_for_mac_unknown FROM flow ORDER BY 1
                """
            case .minutes: """
                SELECT minute, source, actor.key_kind || hex(actor.key), root_pid, hex(destination.key),
                  connections, exact_starts, ended, bytes_sent, bytes_received, bytes_known, bytes_unknown
                FROM flow_minute JOIN actor ON actor.id = flow_minute.actor
                  LEFT JOIN session ON session.id = flow_minute.session
                  LEFT JOIN destination ON destination.id = flow_minute.destination ORDER BY 1, 2, 3, 4, 5
                """
            case .hours: """
                SELECT hour, source, actor.key_kind || hex(actor.key), root_pid, class,
                  connections, exact_starts, ended, bytes_sent, bytes_received, bytes_known, bytes_unknown
                FROM flow_hour JOIN actor ON actor.id = flow_hour.actor
                  LEFT JOIN session ON session.id = flow_hour.session ORDER BY 1, 2, 3, 4, 5
                """
            }
        }
    }

    /// Where the browser's connections went that were ever stored for an agent.
    var lentPlaces: Set<UInt8> {
        Set(connections.values.filter { $0.isBrowsers && $0.wasAgents }.map(\.place))
    }

    /// The minutes or the hours in which a connection of the browser's began whose first answer was not its last, as a
    /// table gives them.
    func revisedStarts(_ tier: RollUpTier) -> Set<String> {
        Set(connections.values.filter { $0.isBrowsers && $0.wasProvisional }.compactMap { connection in
            tier.start(of: Made.time(connection.firstSeen).stored).map { "\($0)" }
        })
    }

    /// A table's rows in both stores.
    func rows(_ table: Table) async throws -> (late: [[String]], never: [[String]]) {
        try await (late.rows(table.sql), never.rows(table.sql))
    }
}
