// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore

/// Ten made-up minutes of a sampling provider, drawn from a seed: some programs of each kind, their connections, and
/// what happens to Sight meanwhile. It is over when every connection has ended and everything is written.
struct PipelineAfternoon {
    private static let look = 5.0
    private static let length = 600.0

    private var random: SeededGenerator
    private(set) var programs: [ProcessKey: PipelineProgram] = [:]
    /// Every connection a look saw.
    private(set) var flows: [PipelineFlow] = []
    private var planned: [(flow: PipelineFlow, end: Double)] = []
    private var open: [(flow: PipelineFlow, end: Double)] = []
    /// How many connections were open over a restart.
    private var again = 0
    private(set) var refused = 0
    private(set) var failed = 0
    /// The far ends stored that no signature settled, those of a crash included.
    private(set) var unsettled = 0
    /// The far ends the store left out because its session's row has another program.
    private(set) var leftOut = 0
    /// Where the program of each connection's session was when a look first saw the connection.
    private(set) var copies: [ConnectionID: Observed<ObservedString>] = [:]
    private var now = 0.0
    private var browsers = PipelineProgram.browsers
    /// The store's clocks, where a test has them.
    private let time: TimedStore?
    /// What the test does after each look, given the second it is.
    private let afterLook: (Double) async throws -> Void

    init(seed: UInt64, by time: TimedStore? = nil, afterLook: @escaping (Double) async throws -> Void = { _ in }) {
        self.time = time
        self.afterLook = afterLook
        random = SeededGenerator(state: seed)
        for number in 0 ..< 20 {
            let pid = Int32(100 + number)
            let program = number < 12 ? Self.program(pid, number, &random) : Self.agents(pid, number, &random)
            programs[program.key] = program
        }
        let all = programs.values.sorted { $0.pid < $1.pid }
        var planned = (1 ... 240).map { number in
            let start = Double.random(in: 0 ... Self.length, using: &random)
            let end = start + Double.random(in: 1 ... 200, using: &random)
            let program = all[Int.random(in: 0 ..< all.count, using: &random)]
            return (flow: PipelineFlow(number, program, at: start), end: end)
        }
        // An app that is gone early, and an agent's tool that is gone late. A connection of each ends with it, which is
        // when the pipeline asks whether the process is gone too.
        for (number, exit) in [(10, 100.0), (8, 560)] {
            var program = all[number]
            (program.knownAt, program.signedAt, program.exitsAt) = (0, 0, exit)
            programs[program.key] = program
            planned.removeAll { $0.flow.process == program.key && $0.end > exit }
            planned.append((PipelineFlow(400 + number, program, at: exit - 40), exit))
        }
        self.planned = planned.sorted { $0.flow.firstSeen < $1.flow.firstSeen }
    }

    private static func program(
        _ pid: Int32,
        _ number: Int,
        _ random: inout SeededGenerator
    ) -> PipelineProgram {
        var program: PipelineProgram
        switch number % 6 {
        case 0: program = .browser(pid)
        case 1: program = .helper(pid)
        case 2: program = .tool(pid)
        case 3:
            program = PipelineProgram(
                pid: pid, path: "/opt/example/bin/child", bundle: PipelineProgram.browserBundle
            )
            program.takenFor = .program(path: ObservedString("/opt/example/bin/child"))
        case 5: program = .renamed(pid)
        default: program = .app(pid, "Example \(number)")
        }
        program.knownAt = Double.random(in: 0 ... 300, using: &random)
        program.signedAt = Double.random(in: 0 ... 400, using: &random)
        if Int.random(in: 0 ..< 6, using: &random) == 0, program.takenFor == nil {
            program.signedAt = nil
        }
        return program
    }

    /// A tool of an agent, whose session is a browser's or not by the program that session was recognized by. The
    /// program of one is in the app that the longer list adds: its session is a browser's only while that is in use.
    private static func agents(
        _ pid: Int32,
        _ number: Int,
        _ random: inout SeededGenerator
    ) -> PipelineProgram {
        let signedAt = Double.random(in: 0 ... 400, using: &random)
        let isRead = Int.random(in: 0 ..< 6, using: &random) != 0
        var program: PipelineProgram = switch number {
        case 12, 16: .lateAgents(pid, signedAt: isRead ? signedAt : nil)
        case 13, 17: .listedAgents(pid, signedAt: isRead ? signedAt : nil)
        case 14, 18: .toldBrowsers(pid)
        case 15: .copiedAgents(pid)
        default: .toldAgents(pid, inApp: laterBrowser)
        }
        program.knownAt = Double.random(in: 0 ... 300, using: &random)
        return program
    }

    /// A pipeline of this world over a store, at the present moment.
    func bench(over store: FlowStore) -> StoreBench {
        StoreBench(store, Array(programs.values), browsers: browsers, at: now, by: time)
    }

    mutating func run(over first: FlowStore, _ database: FlowsDatabase) async throws {
        var bench = bench(over: first)
        await bench.subscribe()
        while now < Self.length + 300 {
            await bench.pass(Self.look)
            now = bench.now
            await takeLook(&bench)
            try await afterLook(now)
            switch Int.random(in: 0 ..< 60, using: &random) {
            case 0:
                bench = await restart(bench, database)
            case 1:
                // The list with one more app, and back again another time.
                browsers = browsers == PipelineProgram.browsers ? Self.longerList : PipelineProgram.browsers
                bench.core.use(browsers)
            default:
                break
            }
        }
        await bench.commit()
        count(bench)
    }

    /// The app that the longer list adds. It runs by itself, and one agent's program is in it.
    static let laterBrowser = "/Applications/Example 4.app"
    static let longerList = BrowserList(
        bundlePaths: [PipelineProgram.browserBundle, laterBrowser].map { ObservedString($0) },
        signatures: [BrowserSignature(
            teamIdentifier: "EXAMPLETEAM", signingIdentifier: "com.example.web-helper", programName: "web-helper"
        )]
    )

    /// What a look finds now: what began and is still there, and what is gone since the last one.
    private mutating func takeLook(_ bench: inout StoreBench) async {
        while let next = planned.first, next.flow.firstSeen <= now {
            planned.removeFirst()
            guard next.end > now else { continue }
            var flow = next.flow
            flow.firstSeen = now
            note(flow)
            open.append((flow, next.end))
            bench.send(.appeared(flow.record()), of: flow)
        }
        for (flow, _) in open.filter({ $0.end <= now }) {
            bench.send(.ended(flow.record(lastSeen: max(flow.firstSeen, now - Self.look), end: now)), of: flow)
        }
        open.removeAll { $0.end <= now }
        await bench.endLook()
    }

    /// Sight stops, orderly or not, and starts again half a minute later. The connections still open then are new to
    /// it, under identifiers of their own.
    private mutating func restart(_ stopped: StoreBench, _ database: FlowsDatabase) async -> StoreBench {
        var stopped = stopped
        if Bool.random(using: &random) {
            _ = await stopped.quit()
        } else {
            await stopped.commit()
            let held = Set(stopped.core.waiting.connections(of: .sampling))
            flows.removeAll { held.contains($0.id) }
        }
        count(stopped)
        now += 30
        time?.clock.advance(by: 30)
        open = open.filter { $0.end > now }.map { flow, end in
            again += 1
            var flow = flow
            flow.number = 1000 + again
            flow.firstSeen = now
            return (flow, end)
        }
        for key in programs.keys {
            programs[key]?.changeCopy()
        }
        open.forEach { note($0.flow) }
        var next = bench(over: FlowStore(database: database.database, clock: HandClock()))
        await next.subscribe(open.map(\.flow))
        return next
    }

    private mutating func note(_ flow: PipelineFlow) {
        flows.append(flow)
        copies[flow.id] = programs[flow.process].flatMap { $0.session == nil ? nil : $0.rootProgram.path }
    }

    private mutating func count(_ stopped: StoreBench) {
        leftOut += stopped.store.farEndsLeftOut
        var core = stopped.core
        // After a quit nothing is left of them. After a crash nothing would count them, but here.
        core.countUnsettled()
        refused += core.counts.changesRefused
        failed += core.counts.writesFailed
        let left = core.counts.farEndsUnsettled
        unsettled += left.unsigned + left.timeLimit + left.roomLimit + left.quitting
    }
}
