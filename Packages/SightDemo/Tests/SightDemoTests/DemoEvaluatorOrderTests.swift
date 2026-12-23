// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightNet
import SightPolicy
import Testing

/// What the evaluator gives the sample day's connections depends on each connection, the table and nothing else: not on
/// the order they are asked in, what was asked before, or which day the sample day is.
struct DemoEvaluatorOrderTests {
    /// What each connection gets when all are asked once, in the day's order.
    static func answers(_ day: EvaluatedDay) throws -> [ConnectionID: Evaluation] {
        try Dictionary(uniqueKeysWithValues: day.asked.map { try ($0.connection, day.evaluation(of: $0)) })
    }

    /// Each is asked twice, among all the others, so the evaluators of the day's tables are asked in turns too.
    @Test(arguments: 1 ... 10)
    func `the answers are the same in whatever order the connections are asked`(_ seed: UInt64) throws {
        let day = try EvaluatedDay.standard()
        let answers = try Self.answers(day)
        var generator = SeededGenerator(state: seed)
        for asked in (day.asked + day.asked).shuffled(using: &generator) {
            #expect(try day.evaluation(of: asked) == answers[asked.connection], "\(asked.label), seed \(seed)")
        }
    }

    /// Each connection asked on every table of the day that has its session. Only the telemetry's answer hangs on when:
    /// once it was reached it is not new, and its scope, which does not list it, still has it noted. The held place was
    /// never reached, so it would have been held at any moment.
    @Test func `the answers are the same at any moment of the day, but for the telemetry's`() throws {
        let day = try EvaluatedDay.standard()
        let answers = try Self.answers(day)
        let telemetry = try day.connection(to: SampleDayReview.telemetry)
        var later = 0
        for moment in day.moments {
            for asked in day.asked where day.hasSession(of: asked, at: moment) {
                let given = try day.evaluation(of: asked, at: moment)
                if asked.connection == telemetry.connection, moment > telemetry.start {
                    later += 1
                    #expect(given.decision.verdict == .note)
                    #expect(given.decision.reason == .onNewFloor)
                    #expect(given.signals.kinds == [.autonomousActor])
                } else {
                    #expect(given == answers[asked.connection], "\(asked.label) asked at \(moment)")
                }
            }
        }
        #expect(later > 0)
    }

    /// A table the app made before a session started does not say which project it works in, so the session is held to
    /// the strictest its agent could be under (policy-engine §8.2). Nothing is let through more easily than the day
    /// states, and some of what the day passes is noted, for each agent. So the day is what the product gives only
    /// where the table has a session before its first connection: Claude Code's comes five seconds after it started.
    @Test func `on a table that does not have its session yet, nothing gets less than the day states`() throws {
        let day = try EvaluatedDay.standard()
        let answers = try Self.answers(day)
        var early: Set<ConnectionID> = []
        var noted: Set<ConnectionID> = []
        for moment in day.moments {
            for asked in day.asked where !day.hasSession(of: asked, at: moment) {
                early.insert(asked.connection)
                let given = try day.evaluation(of: asked, at: moment).decision.verdict
                let answer = try #require(answers[asked.connection]).decision.verdict
                #expect(given == answer || (given == .note && answer == .pass), "\(asked.label) asked at \(moment)")
                if given != answer {
                    noted.insert(asked.connection)
                }
            }
        }
        // Every agent's session starts in the day. The bot's has run since long before it.
        let agents = day.asked.filter { $0.key.actor.sessionKind == .agent }
        #expect(early == Set(agents.map(\.connection)))
        for (name, count) in [("Claude Code", 136), ("Cursor", 3), ("Codex", 3)] {
            let actor = try #require(Day.scenario.actors.first { $0.name.untrusted == name })
            #expect(agents.count { $0.actor == actor.id && noted.contains($0.connection) } == count, "\(name)")
        }
        let first = try #require(agents.first { $0.start == Day.at(9, 12, 5) })
        #expect(first.host == "api.anthropic.com")
        #expect(noted.contains(first.connection))
    }

    /// The same day a second later, a leap day and a half year away, and before 1970.
    @Test(arguments: [1, 86400 * 183 + 19800, -86400 * 1737 - 7, -86400 * 366 * 60] as [TimeInterval])
    func `the answers are the same on whatever day the sample day is`(_ seconds: TimeInterval) throws {
        let answers = try Self.answers(EvaluatedDay.standard())
        let moved = try EvaluatedDay(scenario: DemoScenario(now: Day.now.addingTimeInterval(seconds)))
        #expect(try Self.answers(moved) == answers)
        for asked in moved.asked {
            #expect(try moved.stated(asked).verdict == answers[asked.connection]?.decision.verdict)
            #expect(try moved.stated(asked).reason == answers[asked.connection]?.decision.reason)
        }
    }
}

/// A generator that gives the same numbers for the same seed, so that a failed order can be asked again.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
