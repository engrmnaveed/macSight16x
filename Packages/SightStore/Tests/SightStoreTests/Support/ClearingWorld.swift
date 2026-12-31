// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// A made-up stretch of some days in which lists are named, clearings fail and succeed, Sight starts again and
/// connections go on being stored, in a random order. After each step everything a page could read is read, and held
/// against what a plain model says: which connections are a browser's by the list named last, and whether the store
/// has managed to clear them.
struct ClearingWorld {
    /// Who connects. Each goes to one place of its own, so that a minute that names a place names who went there.
    enum Program: UInt8, CaseIterable {
        case firstApp = 1, secondApp, copy, copyUnread, tool
        /// A session of an agent the person added, whose program is in the first app, and one of another agent.
        case agentInApp, agent

        var place: UInt8 {
            rawValue
        }

        /// The app's path, or `nil` for a program that connects for macOS or an agent.
        var app: String? {
            switch self {
            case .firstApp: "/Applications/Browser.app"
            case .secondApp: "/Applications/Another.app"
            case .copy, .copyUnread, .tool, .agentInApp, .agent: nil
            }
        }

        /// The actor all of whose connections are this one's, or `nil` for macOS, for which several connect.
        var key: ActorKey? {
            switch self {
            case .firstApp, .secondApp: app.map(Made.appKey)
            case .agentInApp: ActorKey(of: .session(MadeRoot.added.session))
            case .agent: ActorKey(of: .session(MadeRoot.honest.session))
            case .copy, .copyUnread, .tool: nil
            }
        }

        func attribution(_ number: Int) throws -> FlowAttribution {
            let pid = Int32(5000 + number)
            return switch self {
            case .firstApp, .secondApp: try Made.app(app ?? "", process: Made.process(pid))
            case .copy: try MadeProgram.copy.forSystem(pid)
            case .copyUnread: try MadeProgram.copyUnread.forSystem(pid)
            case .tool: try MadeProgram.tool.forSystem(pid)
            case .agentInApp: try MadeRoot.added.tool(pid)
            case .agent: try MadeRoot.honest.tool(pid)
            }
        }
    }

    /// What a list holds: some of the apps, and the browser's helper by its signature or not.
    struct Named: Hashable {
        var apps: Set<Program>
        var hasHelper: Bool

        var list: BrowserList {
            Made.unrelated.union(BrowserList(
                bundlePaths: apps.compactMap(\.app).map { ObservedString($0) },
                signatures: hasHelper ? [BrowserSignature(
                    teamIdentifier: "BROWSERTEAM", signingIdentifier: "com.example.browser.helper",
                    programName: "browser-helper"
                )] : []
            ))
        }

        /// Whether the writer is handed no far end of it. An unread copy is told by its path alone, once one that was
        /// read is stored: the writer does not know it.
        func isRefused(_ program: Program) -> Bool {
            apps.contains(program == .agentInApp ? .firstApp : program) || hasHelper && program == .copy
        }

        func holds(_ program: Program) -> Bool {
            isRefused(program) || hasHelper && program == .copyUnread
        }
    }

    /// A connection, by its number.
    struct Connection {
        let program: Program
        var hasFarEnd: Bool
    }

    /// A read that has begun, and the connections whose far ends it has met.
    struct Read {
        let begun: Int
        let met: Set<Int>
    }

    private(set) var fixture: FlowStoreFixture
    private var store: FlowStore
    private var random: SeededGenerator
    private var now = 100.0
    private var connections: [Int: Connection] = [:]
    /// The list named last since the last start.
    private var named: Named?
    /// The connections that are a browser's, as far as the last naming or the last search could tell.
    private var browsers: Set<Int> = []
    /// Whether some of them still have a far end, or no list was named yet.
    private var isOwed = false
    private var isFailing = false
    private var reads: [Read] = []
    /// How often it was open to a read, and how often it was not.
    private(set) var given = 0
    private(set) var refused = 0

    init(seed: UInt64) async throws {
        random = SeededGenerator(state: seed)
        fixture = try await FlowStoreFixture.make()
        store = fixture.store
        named = Named(apps: [], hasHelper: false)
    }

    mutating func play(steps: Int) async throws {
        for _ in 0 ..< steps {
            now += Double(Int.random(in: 1 ... 900, using: &random))
            try await step()
            try await check()
        }
    }

    private mutating func step() async throws {
        switch Int.random(in: 0 ..< 100, using: &random) {
        case ..<45: try await open()
        case ..<65: try await name()
        case ..<78: try await work()
        case ..<84: startAgain()
        case ..<92: try await fail(!isFailing)
        case ..<96: try await begin()
        default: end()
        }
    }

    // MARK: - The steps

    private mutating func open() async throws {
        guard let named, let program = Program.allCases.randomElement(using: &random) else { return }
        let number = connections.count + 1
        var flow = try MadeFlow.seen(1, at: now, to: program.place, program.attribution(number))
        flow.identifier = Made.id(number)
        let isRefused = named.isRefused(program)
        let batch = try FlowBatch(changes: [flow.opened(fixture.looks, farEndNotKept: isRefused)])
        if store.database.farEnds.withLock(\.isListOwed) {
            do {
                try await store.write(batch)
                Issue.record("A write passed the closed gate")
            } catch {
                #expect(error == .browsersNotNamed)
            }
            return
        }
        try await store.write(batch)
        connections[number] = Connection(program: program, hasFarEnd: !isRefused)
    }

    private mutating func name() async throws {
        let apps = [Program.firstApp, .secondApp].filter { _ in Bool.random(using: &random) }
        let next = Named(apps: Set(apps), hasHelper: Bool.random(using: &random))
        named = next
        let hasFailed = await Self.isFailed { [store] in try await store.scrubFarEnds(of: next.list) }
        search(next, hasFailed: hasFailed)
    }

    /// The next day's work, which looks for programs the writer could not tell. It does not while a list is owed.
    private mutating func work() async throws {
        now += 86400
        let wasListOwed = store.database.farEnds.withLock(\.isListOwed)
        let hasFailed = await Self.isFailed { [store, now] in try await store.runJobs(at: Made.time(now)) }
        if let named, !wasListOwed {
            search(named, hasFailed: hasFailed)
        } else {
            #expect(!hasFailed, "the rest of the day's work changes no connection")
        }
    }

    private mutating func startAgain() {
        store = FlowStore(database: fixture.flows.database)
        named = nil
        // Nothing says any more which are a browser's.
        browsers = Set(connections.keys)
        isOwed = true
        reads = []
    }

    private mutating func fail(_ fails: Bool) async throws {
        try await fixture.failChanges(fails)
        isFailing = fails
    }

    private mutating func begin() async throws {
        let begun = try? store.database.farEnds.withLock { gate throws(FlowReadError) in try gate.begin() }
        guard let begun else { return }
        try await reads.append(Read(begun: begun, met: stored()))
    }

    private mutating func end() {
        guard let read = reads.popLast() else { return }
        let isGiven = (
            try? store.database.farEnds.withLock { gate throws(FlowReadError) in try gate.end(read.begun) }
        ) !=
            nil
        #expect(!isGiven || read.met.isDisjoint(with: browsers), "a read that met them gave them")
    }

    // MARK: - The model

    private static func isFailed(_ work: () async throws -> some Any) async -> Bool {
        do {
            _ = try await work()
            return false
        } catch {
            return true
        }
    }

    /// Works out which are a browser's as the store does, and clears them unless that failed.
    private mutating func search(_ named: Named, hasFailed: Bool) {
        let isCopyRead = connections.values.contains { $0.program == .copy }
        browsers = Set(connections.filter { _, connection in
            named.holds(connection.program) && (connection.program != .copyUnread || isCopyRead)
        }.keys)
        let toClear = browsers.filter { connections[$0]?.hasFarEnd == true }
        #expect(hasFailed == (isFailing && !toClear.isEmpty))
        isOwed = hasFailed
        guard !hasFailed else { return }
        for number in toClear {
            connections[number]?.hasFarEnd = false
        }
    }

    // MARK: - What is held against it

    /// The connections that have their far ends in the file.
    private func stored() async throws -> Set<Int> {
        let rows = try await fixture.rows("SELECT hex(connection) FROM flow WHERE destination IS NOT 1")
        return try Set(rows.map { try #require(Int($0[0].suffix(8), radix: 16)) })
    }

    private mutating func check() async throws {
        let store = store
        let withFarEnds = Set(connections.filter(\.value.hasFarEnd).keys)
        #expect(try await stored() == withFarEnds)
        #expect((store.clearing != nil) == isOwed)
        guard !isOwed else {
            refused += 1
            for read in FarEndRead.allCases {
                await #expect(throws: FlowReadError.self) { try await read.places(in: store) }
            }
            return
        }
        given += 1
        #expect(withFarEnds.isDisjoint(with: browsers))
        let page = try await store.changes(after: 0, limit: 10000)
        let met = page.records.filter { !$0.facts.isFarEndNotKept }.map(\.facts.connection)
        #expect(Set(met) == Set(withFarEnds.map(Made.id)))
        #expect(try await store.openConnections().records.count == connections.count)
        // The rolled up: no place but of a connection that still has it.
        let places = Set(withFarEnds.compactMap { connections[$0]?.program.place })
        let days = Made.time(0) ..< Made.time(now + 3600)
        let minutes = try await store.minutes(in: days)
        for place in Program.allCases.map(\.place) where !places.contains(place) {
            let there = try FlowMinute.Destination.known(Made.destination(place))
            #expect(!minutes.entries.contains { $0.destination == there })
        }
        let hours = try await store.hours(in: days)
        for program in Program.allCases where !places.contains(program.place) {
            guard let key = program.key else { continue }
            let own = hours.entries.filter { hours.actors[$0.actorID]?.key == key }
            #expect(own.allSatisfy { $0.destinations == .known(.notKept) })
        }
    }
}
