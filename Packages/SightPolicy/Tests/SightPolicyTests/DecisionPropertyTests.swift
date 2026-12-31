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
        var flows = 0
        var labels: Set<Int> = []
        try Self.eachDecision(400) { drawn, asked, signals, decision in
            let plain = drawn.reference.decide(asked.flow, signals, at: asked.moment)
            guard decision == plain else {
                Issue.record("seed \(drawn.seed): \(decision.summary), and by the reference \(plain.summary): \(asked)")
                return
            }
            met[decision.reason, default: 0] += 1
            if let reason = decision.outer?.reason {
                outer[reason, default: 0] += 1
            }
            claimed += decision.isConfirmed ? 0 : 1
            sessionGrants += drawn.table.grants.contains { $0.kind == .session } ? 1 : 0
            flows += 1
            let place = asked.flow.destination
            labels.formUnion((place.boundNames + place.claimedNames).map(\.labelCount))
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
        // Names of every length there is, so also of every length past what a list can hold.
        #expect(Set(1 ... HostName.maximumLabels).subtracting(labels) == [])
    }

    /// The comparison above is only worth what its flows meet. These are the ones that sharing work between sessions of
    /// one agent could get wrong.
    @Test func `the random flows meet sessions of one agent that differ in every way they can`() throws {
        var met: [String: Int] = [:]
        var flows = 0
        try Self.eachDecision(400) { drawn, asked, _, _ in
            flows += 1
            let table = drawn.evaluator.table
            let members = table.members(of: asked.flow.actor)
            for (place, one) in members.enumerated() {
                for other in members[(place + 1)...] where one.actor == other.actor {
                    guard let first = one.session, let second = other.session else { continue }
                    let roots = [first, second].compactMap(\.inTable)
                    let isEnded = [first, second].map { asked.moment.hasEnded($0.root) }
                    let areTwo = first.project != second.project
                    let areUnderEvery = one.isUnderEveryScope && other.isUnderEveryScope
                    let seen: [(String, Bool)] = [
                        ("one project", !areTwo && first.project != .notKnown),
                        ("two projects", areTwo),
                        ("a project not known", first.project == .notKnown || second.project == .notKnown),
                        ("two projects, both under every scope", areTwo && areUnderEvery),
                        ("a rule for one", table.rules.contains { rule in
                            roots.contains { rule.subject == .session($0) }
                        }),
                        ("a grant for one", table.grants.contains { grant in
                            roots.contains { grant.subject == .session($0) }
                        }),
                        ("one ended", isEnded[0] != isEnded[1]),
                    ]
                    for (name, isMet) in seen where isMet {
                        met[name, default: 0] += 1
                    }
                }
            }
            for (name, isMet) in Self.lookups(drawn.evaluator, asked.flow.destination) where isMet {
                met[name, default: 0] += 1
            }
        }
        guard flows >= 400 * Self.flowsPerTable else { return }
        let names = [
            "one project", "two projects", "a project not known", "two projects, both under every scope",
            "a rule for one", "a grant for one", "one ended", "many names", "a second name",
            "keys in slots", "a list searched", "a long list read through",
        ]
        for name in names {
            #expect(met[name, default: 0] > flows / 100, "\(name): \(met[name, default: 0]) of \(flows)")
        }
    }

    /// Which of the ways to look an entry up a flow meets in a table.
    private static func lookups(_ evaluator: PolicyEvaluator, _ destination: FlowDestination) -> [(String, Bool)] {
        let lengths = InternetAddress.Family.allCases.map { evaluator.index.entries.lengths($0).count }
        let longest = evaluator.table.scopes.flatMap(\.lists).map { Int($0.addresses) }.max() ?? 0
        let isSearched = lengths.map { PolicyEvaluator.isSearched(longest, forLengths: $0) }
        return [
            ("many names", destination.names.count > 12),
            ("a second name", destination.secondNamesLeftOut > 0),
            ("keys in slots", evaluator.keys(of: destination).names.keys.count > KeyTable.few),
            ("a list searched", isSearched.contains(true)),
            ("a long list read through", longest > PolicyEvaluator.fewEntries && isSearched.contains(false)),
        ]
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
            #expect((decision.inGuard != nil) == (drawn.table.header.mode == .watch), said)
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
                PolicyEvaluator(TableDecoder.decode(TableEncoder.encode(drawn.table))),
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

    /// Ending the session named first must not bring the agent's grant at place 65 into reach.
    @Test func `the first 64 are counted before taking ended sessions out`() {
        let site = Fixture.named("paste.example")
        let flow = SignalCase.flow(site, from: .session(DecisionCase.session()))
        let held = DecisionCase.scope(alwaysAsk: [.anywhere])
        let table = DecisionCase.table(DecisionCase.policy(scopes: [held]), sessions: [DecisionCase.session()])
        let evaluator = PolicyEvaluator(table)
        let plain = TableReference(table)
        let signals = evaluator.signals(for: flow, facts: SignalCase.quiet)
        let ended = (1 ... 64).map { DecisionCase.grant("paste.example", id: $0) }
        let live = DecisionCase.grant("paste.example", id: 65, for: .actor(Fixture.agentActor))
        for place in [64, 65] {
            let moment = EvaluationMoment(
                time: DecisionCase.now, waitingGrants: ended.prefix(place - 1) + [live], endedSessions: [Fixture.root]
            )
            let decision = evaluator.decide(flow, signals, at: moment)
            #expect(decision == plain.decide(flow, signals, at: moment))
            #expect(decision.verdict == (place == 64 ? .pass : .hold))
        }
    }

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
