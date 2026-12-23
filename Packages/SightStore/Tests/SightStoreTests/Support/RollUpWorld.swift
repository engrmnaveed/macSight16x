// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A made-up stretch of some hours, played one step at a time into a store and into `PlainRollUps`: connections that
/// come late, that are seen again, revised and ended, some inside a gap; a clock set back; a browser that is named part
/// of the way through; connections deleted, as those too old will be; and the job, now and then.
struct RollUpWorld {
    /// Who a connection may be from.
    private enum Who: CaseIterable {
        case terminal, mail, browser, agent, otherSession, otherAgent

        func attribution(_ process: FlowProcess, _ joinFlags: JoinFlags) throws -> FlowAttribution {
            switch self {
            case .terminal: try Made.app("/Applications/Terminal.app", process: process, joinFlags: joinFlags)
            case .mail: try Made.app("/Applications/Mail.app", process: process, joinFlags: joinFlags)
            case .browser: try Made.app("/Applications/Browser.app", process: process, joinFlags: joinFlags)
            case .agent: try Made.agent(Made.root(4001), process: process, joinFlags: joinFlags)
            case .otherSession: try Made.agent(Made.root(4002), process: process, joinFlags: joinFlags)
            case .otherAgent:
                try Made.agent(Made.root(4003, agent: "other-agent"), process: process, joinFlags: joinFlags)
            }
        }
    }

    static let browser = Made.appKey("/Applications/Browser.app")

    let fixture: FlowStoreFixture
    private var random: SeededGenerator
    private var plain = PlainRollUps()

    /// The latest record of each connection opened, by its number.
    private var flows: [UInt8: MadeFlow] = [:]

    /// When it is, in seconds after the hour the world starts on, and when the job is told it is.
    private var now = 0.0
    private var jobTime = 0.0

    private var browserIsNamed = false

    /// The sessions met so far.
    private var roots: [SessionID: SessionRoot] = [:]

    /// How often each case that is rare was met.
    var met: [String: Int] {
        plain.met
    }

    init(seed: UInt64) async throws {
        random = SeededGenerator(state: seed)
        fixture = try await FlowStoreFixture.make()
    }

    // MARK: - One step

    mutating func step() async throws {
        now += Double(Int.random(in: 0 ... 80, using: &random)) / 2
        now += Int.random(in: 0 ..< 25, using: &random) == 0 ? 3600 : 0
        switch Int.random(in: 0 ..< 100, using: &random) {
        case ..<36: try await open()
        case ..<54: try await seeAgain()
        case ..<68: try await revise()
        case ..<72: try await endInsideGap()
        case ..<76: try await takeBack()
        case ..<83: try await delete()
        case ..<85: try await nameBrowser()
        default: try await job()
        }
        if Int.random(in: 0 ..< 4, using: &random) == 0 {
            try await compare("on the way")
        }
    }

    /// The job, run to its end, and what it leaves.
    mutating func job() async throws {
        jobTime += 900
        try await fixture.store.runJobs(at: Made.time(jobTime))
        plain.roll()
        let marks = try await fixture.rows("SELECT ifnull(rolled_through_rev, 0) = next_rev - 1 FROM flow_progress")
        try #require(marks == [["1"]], "the job took every change")
        try await compare("after the job")
    }

    // MARK: - Connections

    private mutating func open() async throws {
        let number = UInt8(flows.count + 1)
        guard number < 200, let who = Who.allCases.randomElement(using: &random) else { return }
        let isExact = Bool.random(using: &random)
        let attribution = try who.attribution(
            Made.process(5000 + Int32(number)),
            Bool.random(using: &random) ? .provisional : []
        )
        var flow = try isExact ? MadeFlow.exact(number, attribution) : MadeFlow(number, attribution)
        // Some come late, some after the clock was set back an hour, some at the first moment of a minute.
        let late = [0, 0, 0, Double(Int.random(in: 0 ... 60, using: &random)) / 2, 3600].randomElement(using: &random)
        flow.firstSeen = now - (late ?? 0)
        if Int.random(in: 0 ..< 5, using: &random) == 0 {
            flow.firstSeen = (flow.firstSeen / 60).rounded(.down) * 60
        }
        flow.lastSeen = max(flow.firstSeen, now)
        flow.firstSeenIsStart = isExact && Bool.random(using: &random)
        switch Int.random(in: 0 ..< 8, using: &random) {
        case 0: flow.remote = .unknown(.notReported)
        case 1: flow.remote = .known(Endpoint(address: .ipv4(127, 0, 0, 1), port: 5432))
        default: flow.remote = .known(Made.address(UInt8.random(in: 1 ... 4, using: &random)))
        }
        if isExact {
            flow.bytes = bytes()
        }
        let isKept = !(browserIsNamed && who == .browser)
        let run = isExact ? fixture.exact : fixture.looks
        try await fixture.write(flow.opened(run, farEndNotKept: !isKept))
        flows[number] = flow
        let destination = try flow.facts().destination.value
        plain.open(number, PlainRollUps.Connection(
            firstSeen: flow.firstSeen,
            source: flow.source,
            actor: attribution.actor.key,
            session: attribution.session,
            destination: isKept ? destination : .notKept,
            startIsExact: flow.firstSeenIsStart,
            bytes: flow.bytes.value
        ))
    }

    private mutating func bytes() -> FlowFact<ByteCounts> {
        switch Int.random(in: 0 ..< 4, using: &random) {
        case 0: .unknown(.notReported)
        case 1: .known(ByteCounts(sent: UInt64(Int64.max), received: UInt64(Int64.max) - 1))
        default:
            .known(ByteCounts(
                sent: UInt64.random(in: 0 ... 9_000_000_000, using: &random),
                received: UInt64.random(in: 0 ... 9_000_000_000, using: &random)
            ))
        }
    }

    /// The number of a connection with no end, or of one that has ended, if there is one.
    private mutating func any(hasEnded: Bool = false, isProvisional: Bool = false) -> UInt8? {
        flows.keys.sorted().filter { number in
            guard plain.connections[number]?.hasEnded == hasEnded else { return false }
            return !isProvisional || flows[number]?.attribution.joinFlags == .provisional
        }.randomElement(using: &random)
    }

    private func isKept(_ number: UInt8) -> Bool {
        plain.connections[number]?.destination != .notKept
    }

    private mutating func seeAgain() async throws {
        guard let number = any(), var flow = flows[number] else { return }
        flow.lastSeen = max(flow.lastSeen, now)
        if flow.source == .contentFilter {
            flow.bytes = bytes()
        }
        if Bool.random(using: &random) {
            flow.end = try FlowEnd(time: Made.time(flow.lastSeen), isExact: false, isInsideGap: false)
        }
        try await fixture.write(flow.updated(farEndNotKept: !isKept(number)))
        flows[number] = flow
        plain.change(number) { connection in
            connection.bytes = flow.bytes.value
            connection.hasEnded = flow.end != nil
        }
    }

    private mutating func endInsideGap() async throws {
        guard let number = any(), let flow = flows[number] else { return }
        try await fixture.write(flow.endedInsideGap(
            from: flow.lastSeen,
            to: flow.lastSeen + 60,
            bytes: flow.source == .contentFilter ? .notReported : .notCovered
        ))
        plain.change(number) { connection in
            connection.bytes = nil
            connection.hasEnded = true
        }
    }

    private mutating func revise() async throws {
        guard let number = any(isProvisional: true),
              let who = (Who.allCases + [.browser, .browser, .browser]).randomElement(using: &random)
        else { return }
        try await revise(number, to: who, keepsFarEnd: !(browserIsNamed && who == .browser))
    }

    /// One that has ended turns out to be a browser's.
    private mutating func takeBack() async throws {
        guard let number = any(hasEnded: true, isProvisional: true) else { return }
        plain.note("ended before it was known")
        try await revise(number, to: .browser, keepsFarEnd: false)
    }

    private mutating func revise(_ number: UInt8, to who: Who, keepsFarEnd keeps: Bool) async throws {
        guard var flow = flows[number] else { return }
        let final = try who.attribution(Made.process(5000 + Int32(number)), .revised)
        try await fixture.write(flow.revised(final, keepsFarEnd: keeps))
        flow.attribution = final
        flows[number] = flow
        plain.change(number) { connection in
            connection.actor = final.actor.key
            connection.session = final.session
            connection.wasRevised = true
        }
        if !keeps, isKept(number) {
            plain.forgetFarEnd(of: number)
        }
    }

    // MARK: - What happens to many

    /// The browser is named once, and its far ends are cleared.
    private mutating func nameBrowser() async throws {
        guard !browserIsNamed else { return }
        browserIsNamed = true
        try await fixture.store.scrubFarEnds(of: [Self.browser])
        plain.scrub(Self.browser)
    }

    /// Some of the ended connections of one minute are deleted, as if they had grown too old: only what the job has
    /// counted ever is, and only of an hour that no late connection comes to any more.
    private mutating func delete() async throws {
        let latest = Made.minute + Int64(now) - 7200
        let counted = plain.connections.filter { number, connection in
            connection.hasEnded && !plain.changed.contains(number)
                && PlainRollUps.start(of: connection.firstSeen, 3600) <= latest
        }
        let minutes = Set(counted.values.map { PlainRollUps.start(of: $0.firstSeen, 60) })
        guard let minute = minutes.sorted().randomElement(using: &random) else { return }
        let there = counted.filter { PlainRollUps.start(of: $0.value.firstSeen, 60) == minute }.keys.sorted()
        let gone = there.prefix(Int.random(in: 1 ... there.count, using: &random))
        let list = gone.compactMap { flows[$0]?.id.rawValue.uuidString.replacing("-", with: "") }
            .map { "x'\($0)'" }.joined(separator: ",")
        try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE connection IN (\(list))") }
        plain.delete(Array(gone))
    }

    // MARK: - What is compared

    /// Holds what the store gives to the plain reading: over everything, and over a span cut anywhere. A world goes no
    /// further once they differ.
    mutating func compare(_ when: Comment) async throws {
        let bounds = [-7200, now + 7200].map { Int64($0) + Int64.random(in: -4000 ... 4000, using: &random) }
        for span in [Int64(-1_000_000) ..< 1_000_000, bounds[0] ..< bounds[1]] {
            let dates = Made.time(Double(span.lowerBound)) ..< Made.time(Double(span.upperBound))
            let isIn = { (start: Int64) in span.contains(start - Made.minute) }
            let minutes = try await read(fixture.store.minutes(in: dates))
            try #require(minutes == plain.current(60).filter { isIn($0.key) }, when)
            let hours = try await read(fixture.store.hours(in: dates))
            try #require(hours == plain.current(3600).filter { isIn($0.key) }, when)
            let everOpened = plain.everOpened.filter { isIn($0.key) }
            try #require(minutes.mapValues(PlainRollUps.count) == everOpened, "what is gone still counts")
            let missing = try await fixture.store.missingConnections(in: dates)
            if plain.changed.isEmpty {
                try #require(missing == plain.missing().filter { isIn($0.key) }, when)
            }
        }
    }

    private mutating func read(_ page: FlowRollUpPage<FlowMinute>) async throws -> [Int64: PlainRollUps.Rows] {
        var rows: [Int64: PlainRollUps.Rows] = [:]
        for entry in page.entries {
            let place: PlainRollUps.Place = switch entry.destination {
            case let .known(key): .known(key)
            case .notKnown: .notKnown
            }
            let key = try await key(entry.source, entry.actorID, entry.sessionID, place, in: page.actors)
            #expect(rows[entry.minute, default: [:]].updateValue(entry.tally, forKey: key) == nil)
        }
        #expect(page.unreadable == 0)
        #expect(page.entries.map(\.minute) == page.entries.map(\.minute).sorted())
        return rows
    }

    private mutating func read(_ page: FlowRollUpPage<FlowHour>) async throws -> [Int64: PlainRollUps.Rows] {
        var rows: [Int64: PlainRollUps.Rows] = [:]
        for entry in page.entries {
            let place = try #require(PlainRollUps.Place(entry.destinations))
            let key = try await key(entry.source, entry.actorID, entry.sessionID, place, in: page.actors)
            #expect(rows[entry.hour, default: [:]].updateValue(entry.tally, forKey: key) == nil)
            #expect(entry.serviceKey == nil)
        }
        #expect(page.unreadable == 0)
        return rows
    }

    private mutating func key(
        _ source: ConnectionProviderID,
        _ actorID: ActorID,
        _ sessionID: SessionID?,
        _ place: PlainRollUps.Place,
        in actors: [ActorID: FlowActor]
    ) async throws -> PlainRollUps.Key {
        if let sessionID, roots[sessionID] == nil {
            roots[sessionID] = try await fixture.store.session(sessionID)?.session.root
        }
        let actor = try #require(actors[actorID])
        return PlainRollUps.Key(
            source: source,
            actor: actor.key,
            session: sessionID.flatMap { roots[$0] },
            place: place
        )
    }
}
