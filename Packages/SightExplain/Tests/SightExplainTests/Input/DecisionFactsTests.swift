// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightPolicy
import Testing

/// What a decision is made of, and which parts contradict each other.
struct DecisionFactsTests {
    /// A decision, with a rule's reason unless another is given: a rule can have any verdict, so a test of something
    /// else does not meet the table of reasons and verdicts (`ReasonVerdictTests`).
    static func facts(
        verdict: Verdict = .stop,
        reason: ReasonCode? = .rule,
        isConfirmed: Bool = true,
        outer: Subject? = nil,
        actor: Subject.Kind = .agent,
        onNew: OnNew? = nil,
        history: DecisionFacts.History = .whole,
        signals: [DecisionSignal] = [],
        hold: HoldAnswer? = nil,
        canEnforce: Observed<Bool> = .known(true)
    ) throws -> DecisionFacts {
        try DecisionFacts(
            verdict: verdict,
            reason: reason,
            isConfirmed: isConfirmed,
            outer: outer,
            actor: actor,
            onNew: onNew,
            history: history,
            signals: signals,
            hold: hold,
            canEnforce: canEnforce
        )
    }

    static func answer(
        _ outcome: HoldFacts.Outcome = .keptStoppedByYou,
        endedAt: Observed<Date> = .known(SampleTime.at(9, 40, 31)),
        heldFor: Observed<Duration> = .known(.seconds(24))
    ) throws -> HoldAnswer {
        try HoldAnswer(outcome: outcome, endedAt: endedAt, heldFor: heldFor)
    }

    @Test func `a decision keeps what it was given`() throws {
        let signal = try DecisionSignalTests.sample(.away)
        let facts = try Self.facts(verdict: .note, reason: .scored, signals: [signal])
        #expect(facts.verdict == .note)
        #expect(facts.reason == .scored)
        #expect(facts.actor == .agent)
        #expect(facts.signals == [signal])
        #expect(facts.hold == nil)
        #expect(facts.canEnforce == .known(true))
    }

    @Test func `a decision with no reason given has none, never a made-up one`() throws {
        #expect(try Self.facts(reason: nil).reason == nil)
    }

    @Test func `a hold's answer goes with a hold and nothing else`() throws {
        for verdict in Verdict.allCases where verdict != .hold {
            #expect(throws: DecisionRefusal.holdForAnotherVerdict) {
                try Self.facts(verdict: verdict, hold: Self.answer())
            }
        }
        #expect(throws: Never.self) { try Self.facts(verdict: .hold, reason: .alwaysAsk, hold: Self.answer()) }
        // The table of reasons and verdicts is checked first: a hold's answer cannot make a pair possible.
        #expect(throws: DecisionRefusal.reasonCannotHaveVerdict) {
            try Self.facts(verdict: .stop, reason: .alwaysAsk, hold: Self.answer())
        }
    }

    /// A hold that was answered ran in a filter that could hold: it cannot sit beside a provider that cannot.
    @Test func `an answered hold is refused beside a provider that cannot enforce, not beside an unknown one`() throws {
        #expect(throws: DecisionRefusal.holdWithoutEnforcement) {
            try Self.facts(verdict: .hold, hold: Self.answer(), canEnforce: .known(false))
        }
        #expect(throws: Never.self) {
            try Self.facts(verdict: .hold, hold: Self.answer(), canEnforce: .unknown(.notReported))
        }
    }

    @Test func `a time held that is negative is refused, and an unknown one is not`() {
        #expect(throws: DecisionRefusal.durationNegative) { try Self.answer(heldFor: .known(.seconds(-1))) }
        #expect(throws: Never.self) { try Self.answer(heldFor: .unknown(.notReported)) }
        #expect(throws: Never.self) { try Self.answer(endedAt: .unknown(.notCovered)) }
    }

    @Test func `the enclosing agent goes with the reason that names it, and with no other`() throws {
        let outer = try Subjects.registered("Claude Code")
        for reason in ReasonCode.allCases where reason != .outerSession {
            // A verdict the reason can have, so that the table of reasons and verdicts does not refuse it first.
            let verdict: Verdict = reason == .onNewFloor ? .hold : try #require(reason.possibleVerdicts.first)
            #expect(throws: DecisionRefusal.outerWithoutOuterSessionReason) {
                try Self.facts(
                    verdict: verdict,
                    reason: reason,
                    outer: outer,
                    onNew: reason == .onNewFloor ? .hold : nil
                )
            }
        }
        #expect(throws: DecisionRefusal.outerWithoutOuterSessionReason) {
            try Self.facts(reason: nil, outer: outer)
        }
        #expect(throws: Never.self) { try Self.facts(reason: .outerSession, outer: outer) }
        #expect(throws: Never.self) { try Self.facts(reason: .outerSession, outer: nil) }
    }

    /// Only an agent or a bot has a session, so only one can enclose another's.
    @Test(arguments: [Subject.Kind.app, .system, .possibleAgent, .program, .notKnown])
    func `an enclosing actor that is not an agent or a bot is refused`(_ kind: Subject.Kind) throws {
        let outer = switch kind {
        case .system: try Subjects.system()
        case .notKnown: try Subjects.notKnown()
        case .app, .agent, .bot, .possibleAgent, .program: try Subjects.observed("Zed", kind: kind)
        }
        #expect(throws: DecisionRefusal.outerNotAnAgentOrBot) { try Self.facts(reason: .outerSession, outer: outer) }
    }

    @Test func `an enclosing agent or bot is accepted`() throws {
        #expect(throws: Never.self) { try Self.facts(reason: .outerSession, outer: Subjects.registered("Claude Code")) }
        #expect(throws: Never.self) { try Self.facts(reason: .outerSession, outer: Subjects.bot("OpenClaw")) }
    }

    @Test func `printing a decision shows nothing of its parts`() throws {
        let outer = try Subjects.observed("do-not-print.example", kind: .agent)
        let facts = try Self.facts(reason: .outerSession, outer: outer)
        #expect(String(describing: facts) == "<decision>")
        #expect(String(reflecting: facts) == "<decision>")
        #expect(Mirror(reflecting: facts).children.isEmpty)
        #expect(try String(describing: Self.answer()) == "<hold answer>")
    }
}
