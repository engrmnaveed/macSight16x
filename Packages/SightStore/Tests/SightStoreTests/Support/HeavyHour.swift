// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A fixed script for two starts of Sight on one day. Most connections come from looks. A second, scripted source
/// gives some exact records too, so there are real host names to lose and byte counts to add even on a small run.
struct HeavyHour {
    static let sources: [ProviderCapabilities] = [.sampling, .contentFilter(watchOnly: true)]
    static let restart = 1800 ..< 1830
    static let sleep = 2400 ..< 2520
    static let watched = 600 ..< 1200
    static let change = 2940
    static let breaks: [(span: Range<Int>, reason: GapReason)] = [
        (450 ..< 475, .fellBehind), (1320 ..< 1350, .switchedOff), (1470 ..< 1485, .subscriberFellBehind),
        (restart, .notRunning), (sleep, .notRunning),
    ]

    /// The reason to expect no place at the end, independent of the browser rule. Two cases lose a place already
    /// stored when the app joins the list. The browser inside an ordinary agent's session keeps its places.
    enum Omission: Int, CaseIterable {
        case place, signature, lateSignature, lostSession, addedApp, addedSession, signedAfterEnd

        var joinsLater: Bool {
            self == .addedApp || self == .addedSession
        }
    }

    struct Program {
        let made: PipelineProgram
        var omitted: Omission?
    }

    struct Life {
        let program: Program
        let first: ObservedConnection
        let final: ObservedConnection
        let insideGap: Bool
    }

    let programs: [Program]
    let looks: [Int]
    let lives: [Life]
    let index: [ConnectionID: Int]
    let events: [Int: [ConnectionEvent]]

    private static let late = [
        Program(made: PipelineProgram(pid: 300, path: "/opt/example/bin/late", signedAt: 50)),
        Program(made: .renamed(301, signedAt: 50), omitted: .signedAfterEnd),
    ]

    var signedLate: ArraySlice<Life> {
        lives.suffix(Self.late.count)
    }

    private static func starts(in looks: [Int]) -> [Int] {
        looks.indices.filter { offset in
            let second = looks[offset]
            return second > 15 && second < 3580 && !(1450 ... 1485).contains(second)
                && !(1780 ... 1830).contains(second) && !(2380 ... 2400).contains(second)
        }
    }

    init(count: Int) {
        var programs = Self.programs()
        let looks = (0 ... 3600).filter { second in
            (Self.watched.contains(second) || second.isMultiple(of: 5))
                && !Self.breaks.contains { $0.span.lowerBound < second && second < $0.span.upperBound }
        }
        var lives: [Life] = []
        var events: [Int: [ConnectionEvent]] = [:]
        func add(_ index: Int, _ start: Int, _ last: Int, _ end: Int, exact: Bool = false, inGap: Bool = false) {
            let program = programs[index]
            let marker = program.omitted.map { "private-hour-\($0.rawValue)" } ?? "kept-hour"
            let flow = PipelineFlow(
                lives.count + 1, program.made, at: Double(start), host: exact ? marker + ".example.net" : nil
            )
            let life = Self.life(program, flow, last, end, inGap)
            lives.append(life)
            events[start, default: []].append(.appeared(life.first))
            if !inGap {
                events[end, default: []].append(.ended(life.final))
            }
        }
        // Exercise every privacy case even at the smaller load, on both sides of the change of list.
        for start in [5, 3000] {
            for index in [0, 1, 2, 3, 40, 41, 42] {
                add(index, start, start + 25, start + 30, exact: true)
            }
        }
        // Neither the resync nor the restart reports these open connections again.
        add(4, 1440, 1470, 1485, inGap: true)
        add(40, 1770, 1800, 1830, inGap: true)
        // An exact source is read through its last event.
        for end in [1800, 3600] {
            add(5, end - 30, end, end, exact: true)
        }
        var random = SeededGenerator(state: 0x1607_2027)
        let starts = Self.starts(in: looks)
        while lives.count < count - Self.late.count {
            let start = starts.randomElement(using: &random)!
            let limit = [1470, 1800, 3600].first { $0 > looks[start] }!
            var end = min(looks.count - 1, start + Int.random(in: 1 ... 12, using: &random))
            while looks[end] > limit {
                end -= 1
            }
            let index = lives.count < 120 ? lives.count % programs.count
                : programs.indices.randomElement(using: &random)!
            add(index, looks[start], looks[end - 1], looks[end], exact: random.next().isMultiple(of: 10))
        }
        // Add these last so neither process can make another connection that gives the store its signature.
        for program in Self.late {
            programs.append(program)
            add(programs.count - 1, 5, 35, 35, exact: true)
        }
        (self.programs, self.looks) = (programs, looks)
        index = Dictionary(uniqueKeysWithValues: lives.indices.map { (lives[$0].first.id, $0) })
        (self.lives, self.events) = (lives, events)
    }

    /// Forty independent programs and sixty sessions of three agents. Many sessions run the same tools.
    private static func programs() -> [Program] {
        var programs = (0 ..< 40).map { Program(made: .app(Int32(100 + $0), "Example \($0)")) }
        programs[0] = Program(made: .browser(100), omitted: .place)
        programs[1] = Program(made: .renamed(101, signedAt: 0), omitted: .signature)
        programs[2] = Program(made: .app(102, "Example 4"), omitted: .addedApp)
        programs[3].omitted = .lostSession
        programs[4] = Program(made: .app(104, "Other"))
        var child = PipelineProgram.browser(200)
        child.session = Made.root(4200)
        programs.append(Program(made: child))
        programs.append(Program(made: .listedAgents(201, signedAt: 10), omitted: .lateSignature))
        programs.append(Program(
            made: .toldAgents(202, inApp: PipelineAfternoon.laterBrowser), omitted: .addedSession
        ))
        for index in 3 ..< 60 {
            let pid = Int32(index + 200)
            var tool = PipelineProgram(pid: pid, path: "/opt/example/bin/tool-\(index % 16)")
            tool.session = Made.root(pid + 4000, agent: "example-agent-two")
            tool.rootProgram = SessionRootProgram(
                path: .known(ObservedString("/opt/example/bin/second")),
                signing: .known(Made.signing("com.example.two"))
            )
            programs.append(Program(made: tool))
        }
        return programs
    }

    private static func life(
        _ program: Program,
        _ flow: PipelineFlow,
        _ last: Int,
        _ end: Int,
        _ insideGap: Bool
    ) -> Life {
        let exact = flow.source == .contentFilter
        let number = flow.number
        var first = flow.record()
        if let reason = program.omitted {
            // A different pair for every reason. Sixteen bytes avoid accidental matches in a large SQLite file.
            let suffix = UInt64(reason.rawValue + 1)
            first.local = .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_F00D_0001, low: suffix), port: 51000))
            first.remote = .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_F00D_0002, low: suffix), port: 443))
        }
        var final = first
        final.lastSeen = StoreBench.streamTime(Double(exact ? end : last))
        final.end = ConnectionEnd(time: StoreBench.streamTime(Double(end)), isExact: exact)
        if exact {
            final.bytes = .known(ByteCounts(sent: UInt64(number + 10), received: UInt64(3 * number + 20)))
        }
        return Life(program: program, first: first, final: final, insideGap: insideGap)
    }
}

extension HeavyHour.Program {
    /// Give the seam a working folder, which must never follow a process into its row.
    static let directory = "/tmp/example-hour-private-directory"

    func answer(at second: Double) -> FlowAnswer {
        let given = made.answer(at: second)
        let answer = SessionAttribution.answered(ProcessAnswer(
            attribution: given.answer!.attribution,
            mayHaveLostSession: omitted == .lostSession,
            rootProgram: given.answer?.rootProgram
        ))
        var records = given.records
        records[0].workingDirectory = .known(ObservedString(Self.directory))
        return FlowAnswer(answer, records, answer, of: made.key)
    }

    func session(at second: Int) -> AgentSession? {
        guard let root = made.session else { return nil }
        let program = made.answer(at: Double(second)).answer!.rootProgram!
        return SampleDaySession(root, program, project: nil, midnight: Made.time(0))!
            .seen(at: StoreBench.streamTime(Double(second)))
    }
}
