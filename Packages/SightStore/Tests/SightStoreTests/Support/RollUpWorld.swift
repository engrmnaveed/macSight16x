// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A made-up stretch of some hours or months, played one step at a time into a store and into `PlainRollUps`:
/// connections that come late, that are seen again, revised and ended, some inside a gap; a clock set back; a browser
/// that is named part of the way through; connections deleted; and the job, now and then.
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
    let pace: Pace
    var random: SeededGenerator
    var plain = PlainRollUps()

    /// The latest record of each connection opened, by its number.
    private var flows: [UInt8: MadeFlow] = [:]

    /// When it is, in seconds after the hour the world starts on, and when the job is told it is.
    private(set) var now = 0.0
    private var jobTime = 0.0

    /// The day whose deletions were last done.
    private var retained: Int64?

    /// The run in which Sight has read since it was last off.
    private var sight: (id: FlowRunID, run: FlowRun)?

    private var browserIsNamed = false

    /// The sessions met so far.
    var roots: [SessionID: SessionRoot] = [:]

    /// How often each case that is rare was met.
    var met: [String: Int] {
        plain.met
    }

    /// How a world passes.
    enum Pace {
        /// Some hours, in which nothing grows old: connections are deleted at the world's own choice.
        case hours

        /// Some months, with a while in which much happens and then hours or days in which nothing does. What is
        /// deleted is what the job finds too old.
        case months
    }

    init(seed: UInt64, pace: Pace = .hours) async throws {
        self.pace = pace
        random = SeededGenerator(state: seed)
        fixture = try await FlowStoreFixture.make()
    }

    // MARK: - One step

    /// Lets some time pass.
    private mutating func wait() async throws {
        now += Double(Int.random(in: 0 ... 80, using: &random)) / 2
        switch pace {
        case .hours: now += Int.random(in: 0 ..< 25, using: &random) == 0 ? 3600 : 0
        case .months where Int.random(in: 0 ..< 8, using: &random) == 0: try await beQuiet()
        case .months: break
        }
    }

    /// Some days in which nothing connects. The job runs in them, or Sight is off.
    private mutating func beQuiet() async throws {
        let isOff = Int.random(in: 0 ..< 5, using: &random) == 0
        if isOff {
            sight = nil
        }
        for _ in 0 ..< Int.random(in: 1 ... 12, using: &random) {
            // Not a whole day, so that the hour of the day changes too.
            now += 74000
            if !isOff {
                try await runJob()
            }
        }
    }

    mutating func step() async throws {
        try await wait()
        switch Int.random(in: 0 ..< 100, using: &random) {
        case ..<36: try await open()
        case ..<54: try await seeAgain()
        case ..<68: try await revise()
        case ..<72: try await endInsideGap()
        case ..<76: try await takeBack()
        case ..<83 where pace == .hours: try await delete()
        case 83 ..< 85: try await nameBrowser()
        default: try await job()
        }
        if Int.random(in: 0 ..< 4, using: &random) == 0 {
            try await compare("on the way")
        }
    }

    /// The job, run to its end, and what it leaves.
    mutating func job() async throws {
        try await runJob()
        let marks = try await fixture.rows("SELECT ifnull(rolled_through_rev, 0) = next_rev - 1 FROM flow_progress")
        try #require(marks == [["1"]], "the job took every change")
        try await compare("after the job")
    }

    private mutating func runJob() async throws {
        jobTime += 900
        if pace == .months {
            jobTime = max(jobTime, now)
            try await read()
        }
        let day = FlowRetentionDay.day(of: Made.time(jobTime).stored)
        let calls = try await fixture.runDay(at: jobTime)
        plain.roll()
        if pace == .months, day != retained {
            retained = day
            let reference = try await Double(fixture.number("SELECT retention_reference FROM flow_progress"))
            try plain.retain(
                from: reference - FlowRows.start,
                asked: (0 ..< calls).map { jobTime + Double($0) * 60 }
            )
            try await compareWhatIsLeft()
        }
        jobTime += Double(calls - 1) * 60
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
            connection.end = flow.end == nil ? nil : flow.lastSeen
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
            connection.end = flow.lastSeen + 60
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
        let before = flow.attribution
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
        } else if final.actor.key != before.actor.key || final.session != before.session {
            plain.move(number)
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
        // Ages are measured from a time at which everything that ever went was there already.
        try await fixture.flows.pool.write { [now] connection in
            try connection.execute(sql: """
            DELETE FROM flow WHERE connection IN (\(list));
            UPDATE flow_progress SET retention_reference = max(ifnull(retention_reference, 0), \(Made.time(now).stored))
            """)
        }
        plain.delete(Array(gone))
    }
}

private extension RollUpWorld {
    /// Says that Sight has read until now, in a run that began when it was last off.
    mutating func read() async throws {
        if sight == nil {
            let run = try FlowRun(
                capabilities: .contentFilter(watchOnly: true),
                started: Made.time(jobTime),
                streamOffset: 0,
                offsetSettled: true
            )
            sight = try await (fixture.store.openRun(run), run)
            plain.runs.append(jobTime ... jobTime)
        }
        guard let (id, run) = sight, let began = plain.runs.last?.lowerBound else { return }
        plain.runs[plain.runs.count - 1] = began ... jobTime
        try await fixture.store.write(FlowBatch(runs: [
            FlowRunProgress(run: id, of: run, readThrough: Made.time(jobTime), latestLook: nil, ended: nil),
        ]))
    }
}
