// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Properties of the evaluator's decisions over random tables, flows, facts and moments. Every failure names its seed,
/// which `SIGHT_FUZZ_SEED` runs again.
@Suite("Decisions: properties")
struct DecisionPropertyTests {
    typealias Asked = RandomDecision.Asked

    static let flowsPerTable = 40

    static func eachDecision(
        _ count: Int,
        _ check: (inout RandomDecision, Asked, FlowSignals, Decision) throws -> Void
    ) throws {
        for seed in FuzzRun(defaultCount: count).seeds {
            var drawn = try RandomDecision(seed: seed)
            for _ in 0 ..< flowsPerTable {
                let asked = drawn.asked()
                let signals = drawn.evaluator.signals(for: asked.flow, facts: asked.facts)
                try check(&drawn, asked, signals, drawn.evaluator.decide(asked.flow, signals, at: asked.moment))
            }
        }
    }

    @Test func `the decision is what a plain reading of the table gives, and every answer is met`() throws {
        var met: [ReasonCode: Int] = [:]
        var outer: [ReasonCode: Int] = [:]
        var claimed = 0
        var sessionGrants = 0
        var searched = 0
        var flows = 0
        try Self.eachDecision(400) { drawn, asked, signals, decision in
            let plain = TableReference(drawn.evaluator.table).decide(asked.flow, signals, at: asked.moment)
            guard decision == plain else {
                Issue.record("seed \(drawn.seed): \(decision.summary), and by the reference \(plain.summary): \(asked)")
                return
            }
            met[decision.reason, default: 0] += 1
            if let reason = decision.outer?.reason {
                outer[reason, default: 0] += 1
            }
            claimed += decision.isConfirmed ? 0 : 1
            sessionGrants += drawn.evaluator.table.grants.contains { $0.kind == .session } ? 1 : 0
            searched += drawn.evaluator.table.scopes.contains { scope in
                scope.lists.contains { Int($0.addresses) > PolicyEvaluator.fewEntries }
            } ? 1 : 0
            flows += 1
        }
        // A run chosen by hand may be too short to meet everything.
        guard flows >= 400 * Self.flowsPerTable else { return }
        for reason in ReasonCode.allCases where reason != .otherAccount {
            #expect(met[reason, default: 0] > flows / 1000, "\(reason): \(met[reason, default: 0]) of \(flows)")
        }
        for reason in [ReasonCode.pausedActor, .rule, .never, .alwaysAsk, .scored, .onNewFloor, .lockdown] {
            #expect(outer[reason, default: 0] > 0, "\(reason)")
        }
        #expect(claimed > flows / 100)
        #expect(sessionGrants > flows / 4)
        // Lists long enough to be searched rather than gone through.
        #expect(searched > flows / 4)
    }

    @Test func `a reason stands only beside a verdict it can go with, and the parts agree`() throws {
        try Self.eachDecision(200) { drawn, asked, _, decision in
            let said: Comment = "seed \(drawn.seed): \(decision.summary): \(asked)"
            #expect(decision.reason.possibleVerdicts.contains(decision.verdict), said)
            #expect((decision.outer != nil) == (decision.reason == .outerSession), said)
            let reason = decision.outer?.reason ?? decision.reason
            #expect(reason.possibleVerdicts.contains(decision.verdict) && reason != .outerSession, said)
            #expect((decision.rule != nil) == (reason == .rule), said)
            #expect((decision.grant != nil) == (reason == .grant), said)
            #expect(decision.isConfirmed || [.rule, .never, .alwaysAsk].contains(reason), said)
            #expect(decision.onNew != nil || ![.inScopeNew, .onNewFloor].contains(reason), said)
            #expect((decision.inGuard != nil) == (drawn.evaluator.table.header.mode == .watch), said)
            if let inGuard = decision.inGuard {
                #expect(inGuard.reason.possibleVerdicts.contains(inGuard.verdict), said)
            }
        }
    }

    @Test func `asking for the signals and the decision in one gives what asking for each does`() throws {
        try Self.eachDecision(200) { drawn, asked, signals, decision in
            let both = drawn.evaluator.evaluate(asked.flow, facts: asked.facts, at: asked.moment)
            #expect(both == Evaluation(signals: signals, decision: decision), "seed \(drawn.seed): \(asked)")
        }
    }

    @Test func `the same question gets the same answer, however the policy was listed and the table sent`() throws {
        for seed in FuzzRun(defaultCount: 100).seeds {
            var drawn = try RandomDecision(seed: seed)
            let again = try [
                PolicyEvaluator(TableDecoder.decode(TableEncoder.encode(drawn.evaluator.table))),
                PolicyEvaluator(drawn.inputs.shuffled(seed: seed).compile(suffixes: drawn.suffixes)),
            ]
            for _ in 0 ..< Self.flowsPerTable {
                let asked = drawn.asked()
                let decision = DecisionLooseningTests.decide(drawn.evaluator, asked)
                for evaluator in [drawn.evaluator] + again {
                    #expect(DecisionLooseningTests.decide(evaluator, asked) == decision, "seed \(seed): \(asked)")
                }
            }
        }
    }

    // MARK: Watch

    @Test func `in Watch nothing is held, only a pause or a Stop rule stops, and Guard is as strict`() throws {
        var stopped = 0
        for seed in FuzzRun(defaultCount: 200).seeds {
            var drawn = try RandomDecision(seed: seed)
            let watch = try drawn.evaluator { $0.mode = .watch }
            let guarded = try drawn.evaluator { $0.mode = .guard }
            for _ in 0 ..< Self.flowsPerTable {
                let asked = drawn.asked()
                let watched = DecisionLooseningTests.decide(watch, asked)
                let inGuard = DecisionLooseningTests.decide(guarded, asked)
                let said: Comment = "seed \(seed): \(watched.summary) and \(inGuard.summary): \(asked)"
                #expect(watched.inGuard == inGuard.answer, said)
                #expect(!watched.verdict.isStricter(than: inGuard.verdict), said)
                switch watched.verdict {
                case .pass:
                    #expect(watched.reason == .watch, said)
                case .stop:
                    let reason = watched.outer?.reason ?? watched.reason
                    #expect([.pausedActor, .pausedAllAgents, .rule].contains(reason), said)
                    stopped += 1
                case .note, .hold:
                    Issue.record("seed \(seed): Watch gave \(watched.summary)")
                }
            }
        }
        #expect(stopped > 0)
    }

    // MARK: Grants

    @Test func `a grant of a session that ended, and one past the first 64 that wait, are as if never given`() throws {
        // Each flow has a table of its own to compile, so there are fewer.
        try Self.eachDecision(60) { drawn, asked, signals, _ in
            guard case let .session(session) = asked.flow.actor else { return }
            let moment = asked.moment
            let ended = EvaluationMoment(
                time: moment.time,
                waitingGrants: moment.waitingGrants,
                endedSessions: [session.root]
            )
            let own = try Grant.Subject.session(root: session.root)
            let without = try drawn.evaluator { $0.grants.removeAll { $0.subject == own } }
            let read = EvaluationMoment(
                time: moment.time,
                waitingGrants: moment.waitingGrants.prefix(64).filter { $0.subject != own }
            )
            let dead = drawn.evaluator.decide(asked.flow, signals, at: ended)
            #expect(dead == without.decide(asked.flow, signals, at: read), "seed \(drawn.seed): \(asked)")
        }
    }
}
