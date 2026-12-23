// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// An agent started inside another agent's session is held to the outer session's limits too (`docs/decisions.md`
/// #50 e, policy-engine §8.2).
@Suite("Decisions: sessions inside sessions")
struct DecisionOuterTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    /// A session of the agent whose registry preset is Model only.
    static let strict = TableFixture.root(pid: 50, agent: Fixture.otherAgent)
    /// A session of an agent with no scope.
    static let unlisted = TableFixture.root(pid: 51, agent: Case.unlisted)
    static let docs = Fixture.named("docs.example")

    /// The decision on a flow of the fixture's session, started inside others, all of which the table knows.
    static func decide(
        _ destination: FlowDestination = docs,
        inside outer: [SessionRoot] = [strict],
        under policy: Policy = Case.policy(),
        history: DestinationHistory = .none
    ) -> Decision {
        let session = Case.session(inside: outer)
        return Case.decide(
            destination,
            from: .session(session),
            under: policy,
            sessions: [session] + outer.map { Case.session($0) },
            history: history
        )
    }

    /// The inner agent alone would reach documentation; the outer one may reach its model provider only.
    @Test func `an agent does not widen its reach by starting another agent, however either was recognized`() {
        let inner = Case.decide(Self.docs, under: Case.policy())
        #expect(inner.answer == Answer(verdict: .pass, reason: .inScope))
        for rule in [MatchRule.codeSignature, .executablePath] {
            let outer = TableFixture.root(pid: 50, agent: Fixture.otherAgent, rule: rule)
            let decision = Self.decide(inside: [outer])
            #expect(decision.answer == Answer(verdict: .stop, reason: .outerSession))
            #expect(decision.outer == Decision.Outer(root: outer, reason: .onNewFloor))
            // What the rest says is the outer session's.
            #expect(decision.onNew == .stop && decision.scope == nil)
        }
    }

    @Test func `an outer session that is no stricter changes nothing, not even the reason`() {
        let first = Fixture.named("new.example")
        // Both are held: the inner agent by its score, the outer one, with no scope, by the same.
        let own = Case.decide(first, under: Case.policy())
        #expect(own.answer == Answer(verdict: .hold, reason: .scored) && own.onNew == .scored)
        #expect(Self.decide(first, inside: [Self.unlisted]) == own)
    }

    @Test func `of several outer sessions the strictest is named, and the first of equals`() {
        let rules = [
            Case.rule(Case.host("docs.example"), .note, id: 1, for: .actor(Fixture.otherAgentActor)),
            Case.rule(Case.host("docs.example"), .hold, id: 2, for: .actor(Case.unlistedActor)),
        ]
        let twin = TableFixture.root(pid: 52, agent: Case.unlisted)
        for chain in [[Self.strict, Self.unlisted, twin], [Self.unlisted, Self.strict, twin]] {
            let decision = Self.decide(inside: chain, under: Case.policy(rules: rules))
            #expect(decision.answer == Answer(verdict: .hold, reason: .outerSession))
            #expect(decision.outer == Decision.Outer(root: Self.unlisted, reason: .rule))
            #expect(decision.rule == TableFixture.ruleID(2))
        }
    }

    @Test func `the outer sessions are those the flow names and those the table names, each once`() {
        let session = Case.session()
        let inStrict = Case.session(inside: [Self.strict])
        let known = [Case.session(Self.strict)]
        for (named, recorded) in [(inStrict, session), (session, inStrict), (inStrict, inStrict)] {
            let decision = Case.decide(
                Self.docs, from: .session(named), under: Case.policy(), sessions: [recorded] + known
            )
            #expect(decision.outer?.root == Self.strict)
        }
        let table = Case.evaluator(Case.policy(), sessions: [inStrict] + known).table
        #expect(table.members(of: .session(inStrict)).compactMap(\.session?.root) == [Fixture.root, Self.strict])
    }

    @Test func `an outer pause stops the sessions inside it, in Watch too`() {
        for mode in Mode.allCases {
            let decision = Self.decide(under: Case.policy(mode, paused: [Fixture.otherAgentActor]))
            #expect(decision.answer == Answer(verdict: .stop, reason: .outerSession), "\(mode)")
            #expect(decision.outer?.reason == .pausedActor)
        }
        // Watch keeps an outer Stop rule, and lets go of an outer scope.
        let rule = Case.rule(.anywhere, .stop, for: .actor(Fixture.otherAgentActor))
        let stopped = Self.decide(under: Case.policy(.watch, rules: [rule]))
        #expect(stopped.answer == Answer(verdict: .stop, reason: .outerSession) && stopped.outer?.reason == .rule)
        let watched = Self.decide(under: Case.policy(.watch))
        #expect(watched.answer == Answer(verdict: .pass, reason: .watch))
        #expect(watched.inGuard == Answer(verdict: .stop, reason: .outerSession))
    }

    // MARK: What names the inner session

    /// What the person said of this very session, a rule or a grant, and what an outer session still holds against it.
    @Test func `a rule or a grant that names the session stands, but not against an outer pause or Stop rule`() {
        let said: [Policy] = [
            Case.policy(rules: [Case.rule(Case.host("docs.example"), .pass, id: 9, for: Fixture.sessionSubject)]),
            Case.policy(grants: [Case.grant("docs.example")]),
        ]
        let outerRules: [RuleSubject] = [
            try! .session(root: Self.strict),
            try! .agentInProject(agent: Fixture.otherAgent, project: Fixture.project),
            .actor(Fixture.otherAgentActor),
        ]
        for policy in said {
            #expect(Self.decide(under: policy).verdict == .pass)
            #expect(Self.decide(under: policy).outer == nil)
            var paused = policy
            paused.paused = Policy.Paused(actors: [Fixture.otherAgentActor], allAgents: false)
            #expect(Self.decide(under: paused).outer?.reason == .pausedActor)
            for subject in outerRules {
                var stopping = policy
                stopping.rules.append(Case.rule(.anywhere, .stop, id: 2, for: subject))
                let decision = Self.decide(under: stopping)
                #expect(decision.answer == Answer(verdict: .stop, reason: .outerSession), "\(subject)")
                #expect(decision.outer?.reason == .rule && decision.rule == TableFixture.ruleID(2))
                // An outer Hold rule is not a Stop.
                var holding = policy
                holding.rules.append(Case.rule(.anywhere, .hold, id: 2, for: subject))
                #expect(Self.decide(under: holding).verdict == .pass, "\(subject)")
                // Nor is a Stop rule that a rule before it answers for the outer session.
                stopping.rules.append(Case.rule(Case.host("docs.example"), .pass, id: 3, for: subject))
                #expect(Self.decide(under: stopping).verdict == .pass, "\(subject)")
            }
        }
    }

    @Test func `a rule for everyone never comes in through an outer session`() {
        var policy = Case.policy(rules: [
            Case.rule(Case.host("docs.example"), .pass, id: 1, for: Fixture.sessionSubject),
            Case.rule(.anywhere, .stop, id: 2),
        ])
        #expect(Self.decide(under: policy).rule == TableFixture.ruleID(1))
        // A grant for the session does not lift the same rule from the session's own flows.
        policy.rules.removeFirst()
        policy.grants = [Case.grant("docs.example")]
        let stopped = Self.decide(under: policy)
        #expect(stopped.answer == Answer(verdict: .stop, reason: .rule) && stopped.outer == nil)
    }

    @Test func `a rule or a grant that names the agent does not stand against an outer session`() {
        let policies = [
            Case.policy(rules: [Case.rule(.anywhere, .pass, for: .actor(Fixture.agentActor))]),
            Case.policy(rules: [Case.rule(.anywhere, .pass, for: Fixture.projectSubject)]),
            Case.policy(grants: [Case.grant("docs.example", for: .actor(Fixture.agentActor))]),
        ]
        for policy in policies {
            #expect(Self.decide(under: policy).answer == Answer(verdict: .stop, reason: .outerSession))
        }
        // One that names the outer agent, or its session, loosens what it may reach, and so the inner one's reach.
        let outer = Case.policy(grants: [Case.grant("docs.example", for: .actor(Fixture.otherAgentActor))])
        #expect(Self.decide(under: outer).answer == Answer(verdict: .pass, reason: .inScope))
    }

    @Test func `a Hold rule that names the session and a grant that answers it keep the outer scope out together`() {
        let hold = Case.rule(Case.host("docs.example"), .hold, for: Fixture.sessionSubject)
        #expect(Self.decide(under: Case.policy(rules: [hold])).answer == Answer(verdict: .hold, reason: .rule))
        // A grant never makes a verdict stricter, whomever it names.
        for subject in [Fixture.grantSession, .actor(Fixture.agentActor)] {
            let policy = Case.policy(rules: [hold], grants: [Case.grant("docs.example", for: subject)])
            #expect(Self.decide(under: policy).answer == Answer(verdict: .pass, reason: .grant))
        }
    }

    // MARK: The outer agent's own history

    @Test func `what is new is asked of the outer agent's own history`() {
        let scopes = [
            Case.scope(1, mayReach: [.anywhere], onNew: .note),
            Case.scope(2, owner: Fixture.otherAgentActor, mayReach: [.anywhere], onNew: .note),
        ]
        func decide(inner: Bool, outer: Bool) -> Decision {
            let reached: Set<KnownDestination> = [SignalCase.name("some.example")]
            return Self.decide(
                Fixture.named("some.example"),
                under: Case.policy(scopes: scopes),
                history: DestinationHistory(
                    byActor: [
                        Fixture.agentActor: inner ? reached : [], Fixture.otherAgentActor: outer ? reached : [],
                    ],
                    onThisMac: [],
                    usualUpload: [:]
                )
            )
        }
        #expect(decide(inner: true, outer: true).answer == Answer(verdict: .pass, reason: .inScope))
        #expect(decide(inner: false, outer: true).answer == Answer(verdict: .note, reason: .inScopeNew))
        let outer = decide(inner: true, outer: false)
        #expect(outer.answer == Answer(verdict: .note, reason: .outerSession))
        #expect(outer.outer?.reason == .inScopeNew && outer.scope == TableFixture.scopeID(2))
    }
}
