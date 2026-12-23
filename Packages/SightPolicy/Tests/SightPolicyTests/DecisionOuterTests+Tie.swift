// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which session is named where the flow's own limits and an outer session's give the same verdict (policy-engine §2).
extension DecisionOuterTests {
    /// The person could widen the session's own scope for the flow, and the outer session would hold the next one.
    @Test func `where the session's own limits and an outer session's give the same verdict the outer one is named`() {
        let first = Fixture.named("new.example")
        // Both are held: the inner agent by its score, the outer one, with no scope, by the same.
        let own = Case.decide(first, under: Case.policy())
        #expect(own.answer == Answer(verdict: .hold, reason: .scored) && own.onNew == .scored)
        let decision = Self.decide(first, inside: [Self.unlisted])
        #expect(decision.answer == Answer(verdict: .hold, reason: .outerSession))
        #expect(decision.outer == Decision.Outer(root: Self.unlisted, reason: .scored) && decision.onNew == nil)
        // The first of the outer sessions that do so.
        let twin = TableFixture.root(pid: 52, agent: Case.unlisted)
        #expect(Self.decide(first, inside: [twin, Self.unlisted]).outer?.root == twin)
        // Lockdown stops what is outside each one's own scope.
        let locked = Self.decide(first, inside: [Self.unlisted], under: Case.policy(.lockdown))
        #expect(locked.answer == Answer(verdict: .stop, reason: .outerSession))
        #expect(locked.outer?.reason == .lockdown)
    }

    @Test func `the same verdict from a rule that notes or holds is an outer session's as well`() {
        for verdict in [Verdict.note, .hold] {
            let rules = [
                Case.rule(Case.host("docs.example"), verdict, id: 1, for: .actor(Fixture.agentActor)),
                Case.rule(Case.host("docs.example"), verdict, id: 2, for: .actor(Fixture.otherAgentActor)),
            ]
            let decision = Self.decide(under: Case.policy(rules: rules))
            #expect(decision.answer == Answer(verdict: verdict, reason: .outerSession))
            #expect(decision.outer?.reason == .rule && decision.rule == TableFixture.ruleID(2))
        }
    }

    // MARK: Where the session's own reason stands

    @Test func `a flow both let through keeps the session's own reason`() {
        // Both may reach documentation.
        let reading = Case.scope(1, owner: Case.unlistedActor, mayReach: [Case.host("docs.example")])
        let passed = Self.decide(inside: [Self.unlisted], under: Case.policy(scopes: [reading]))
        #expect(passed.answer == Answer(verdict: .pass, reason: .inScope) && passed.outer == nil)
    }

    @Test func `a flow the person's own command stops keeps that reason, though an outer session stops it too`() {
        let stop = Case.rule(.anywhere, .stop, for: .actor(Fixture.agentActor))
        let commands: [(Policy, ReasonCode)] = [
            (Case.policy(paused: [Fixture.agentActor]), .pausedActor),
            (Case.policy(allAgentsPaused: true), .pausedAllAgents),
            (Case.policy(rules: [stop]), .rule),
        ]
        #expect(Self.decide().verdict == .stop)
        for (policy, reason) in commands {
            let decision = Self.decide(under: policy)
            #expect(decision.answer == Answer(verdict: .stop, reason: reason) && decision.outer == nil, "\(reason)")
        }
    }

    /// Changing the one rule changes the answer for both agents.
    @Test func `one rule for everyone that holds or notes is the reason, though an outer session meets it too`() {
        for verdict in [Verdict.note, .hold] {
            let rule = Case.rule(Case.host("docs.example"), verdict)
            // Both agents may reach documentation, so nothing else holds or notes the flow.
            let reading = Case.scope(1, owner: Fixture.otherAgentActor, mayReach: [Case.host("docs.example")])
            let decision = Self.decide(under: Case.policy(scopes: [reading], rules: [rule]))
            #expect(decision.answer == Answer(verdict: verdict, reason: .rule) && decision.outer == nil)
            #expect(decision.rule == rule.id)
        }
    }

    /// Changing the one scope, or a grant for the agent, changes the answer for both.
    @Test func `an outer session of the same agent under the same limit is not named`() {
        let first = Fixture.named("new.example")
        let outer = TableFixture.root(pid: 53)
        let own = Case.decide(first, under: Case.policy())
        #expect(Self.decide(first, inside: [outer]) == own)
        let hold = Case.policy(rules: [Case.rule(.anywhere, .hold, for: .actor(Fixture.agentActor))])
        #expect(Self.decide(first, inside: [outer], under: hold).answer == Answer(verdict: .hold, reason: .rule))
        // Past it, one further out that gives the same is.
        #expect(Self.decide(first, inside: [outer, Self.unlisted]).outer?.root == Self.unlisted)
        // In another project the same agent has another scope, which holds the next flow.
        let scopes = [
            Case.scope(1, alwaysAsk: [.anywhere]),
            Case.scope(2, project: Fixture.project, alwaysAsk: [.anywhere]),
        ]
        let sessions = [Case.session(inside: [outer]), Case.session(outer, project: TableFixture.otherProject)]
        let apart = Case.decide(
            first,
            from: .session(sessions[0]),
            under: Case.policy(scopes: scopes),
            sessions: sessions
        )
        #expect(apart.outer == Decision.Outer(root: outer, reason: .alwaysAsk))
        #expect(apart.scope == TableFixture.scopeID(1))
    }

    /// The outer session may be under any of three scopes: two that hold the flow, and the session's own, which stops
    /// it. Only the one stops it, so changing that one is enough, and two milder scopes that agree say nothing of it.
    @Test func `an outer session of the same agent that only milder scopes agree on is not named`() {
        let outer = TableFixture.root(pid: 53)
        // The table keeps its scopes in the order of their projects, so in one of the two the Stop comes last.
        let projects = [Fixture.project, TableFixture.otherProject]
        for (own, other) in zip(projects, projects.reversed()) {
            let scopes = [
                Case.scope(1, alwaysAsk: [.anywhere]),
                Case.scope(2, project: other, alwaysAsk: [.anywhere]),
                Case.scope(3, project: own, never: [.anywhere]),
            ]
            let session = Case.session(inside: [outer], project: own)
            let decision = Case.decide(
                Fixture.named("new.example"),
                from: .session(session),
                under: Case.policy(scopes: scopes),
                sessions: [session]
            )
            #expect(decision.answer == Answer(verdict: .stop, reason: .never) && decision.outer == nil)
            #expect(decision.scope == TableFixture.scopeID(3))
        }
    }

    /// The outer session may be under the scope that holds the flow or under another that holds it too, so changing
    /// the one would not let the next flow through.
    @Test func `an outer session of the same agent that another of its scopes may hold as well is named`() {
        let first = Fixture.named("new.example")
        let outer = TableFixture.root(pid: 53)
        // The inner session's project has no scope of its own, so it is under the default one. The table does not know
        // the outer session yet, and so not which scope that one is under.
        let session = Case.session(inside: [outer], project: TableFixture.otherProject)
        func decide(_ limit: Scope, _ other: Scope) -> Decision {
            Case.decide(
                first,
                from: .session(session),
                under: Case.policy(scopes: [limit, other]),
                sessions: [session]
            )
        }
        let open = Case.scope(2, project: Fixture.project, mayReach: [Case.host("new.example")])
        for reason in [ReasonCode.never, .alwaysAsk] {
            func limit(_ id: Int, _ project: ProjectID?) -> Scope {
                Case.scope(
                    id,
                    project: project,
                    never: reason == .never ? [.anywhere] : [],
                    alwaysAsk: reason == .alwaysAsk ? [.anywhere] : []
                )
            }
            let decision = decide(limit(1, nil), limit(2, Fixture.project))
            #expect(decision.outer == Decision.Outer(root: outer, reason: reason))
            #expect(decision.scope == TableFixture.scopeID(1))
            // Where the other lets the flow through, only the one limit is left, and it is both sessions'.
            let shared = decide(limit(1, nil), open)
            #expect(shared.reason == reason && shared.outer == nil)
        }
    }

    /// The outer session may be under the scope that always asks, which is the inner one's too, or under the default,
    /// which holds what is new and comes first. The Always ask is the one named, and the default would hold the next
    /// flow all the same.
    @Test func `an outer session that the default scope may hold as well is named for the scope that always asks`() {
        let outer = TableFixture.root(pid: 53)
        let session = Case.session(inside: [outer])
        let scopes = [
            Case.scope(1, onNew: .hold),
            Case.scope(2, project: Fixture.project, alwaysAsk: [.anywhere]),
        ]
        func decide(recorded: [FlowSession]) -> Decision {
            Case.decide(
                Fixture.named("new.example"),
                from: .session(session),
                under: Case.policy(scopes: scopes),
                sessions: recorded
            )
        }
        let named = decide(recorded: [session])
        #expect(named.outer == Decision.Outer(root: outer, reason: .alwaysAsk))
        #expect(named.scope == TableFixture.scopeID(2))
        // Where the outer session is known to be in the same project, the one limit is both sessions'.
        let shared = decide(recorded: [session, Case.session(outer)])
        #expect(shared.answer == Answer(verdict: .hold, reason: .alwaysAsk) && shared.outer == nil)
    }
}
