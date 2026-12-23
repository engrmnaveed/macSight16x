// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Several sessions of one agent around one flow. What is said of the agent is worked out once for all of them, so each
/// test here is a way for one session to get what was said of another.
@Suite("Decisions: sessions of one agent")
struct DecisionSharingTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    static let site = Fixture.named("paste.example")
    static let host = Case.host("paste.example")
    static let one = TableFixture.root(pid: 61)
    static let other = TableFixture.root(pid: 62)

    /// The agent's flows are held, whichever session they come from.
    static let holding = Case.scope(alwaysAsk: [.anywhere])

    static let inProject = try! RuleSubject.agentInProject(agent: Fixture.agent, project: Fixture.project)

    static func ruled(_ root: SessionRoot) -> RuleSubject {
        try! .session(root: root)
    }

    static func granted(_ root: SessionRoot) -> Grant.Subject {
        try! .session(root: root)
    }

    /// The decision on a flow of `inner`, started inside `outer`, both of one agent and in the table but for one that
    /// is `missing` from it.
    static func decide(
        _ inner: FlowSession,
        inside outer: FlowSession,
        under policy: Policy,
        missing: SessionRoot? = nil,
        moment: EvaluationMoment = EvaluationMoment(time: Case.now)
    ) -> Decision {
        let session = try! FlowSession(
            root: inner.root,
            kind: inner.kind,
            chain: SessionChain(sessions: [outer.root], leftOut: 0, isComplete: inner.chain.isComplete),
            project: inner.project
        )
        return Case.decide(
            site,
            from: .session(session),
            under: policy,
            sessions: [session, outer].filter { $0.root != missing },
            moment: moment
        )
    }

    // MARK: What names one session

    @Test func `a rule that names one session says nothing of another of the same agent`() {
        let (one, other) = (Case.session(Self.one), Case.session(Self.other))
        let subject = Self.ruled(Self.one)
        let passing = Case.policy(scopes: [Self.holding], rules: [Case.rule(Self.host, .pass, for: subject)])
        #expect(Self.decide(one, inside: other, under: passing).answer == Answer(verdict: .pass, reason: .rule))
        // The other session is held by the scope of both, so neither is named as the outer one.
        let held = Self.decide(other, inside: one, under: passing)
        #expect(held.answer == Answer(verdict: .hold, reason: .alwaysAsk) && held.outer == nil)

        let stopping = Case.policy(rules: [Case.rule(Self.host, .stop, for: subject)])
        let own = Self.decide(one, inside: other, under: stopping)
        #expect(own.answer == Answer(verdict: .stop, reason: .rule) && own.outer == nil)
        let outer = Self.decide(other, inside: one, under: stopping)
        #expect(outer.verdict == .stop && outer.outer == Decision.Outer(root: Self.one, reason: .rule))
    }

    @Test func `a grant for one session lets no other of the same agent through`() {
        let (one, other) = (Case.session(Self.one), Case.session(Self.other))
        let grant = Case.grant("paste.example", for: Self.granted(Self.one))
        for (grants, waiting) in [([grant], []), ([], [grant])] {
            let policy = Case.policy(scopes: [Self.holding], grants: grants)
            let moment = EvaluationMoment(time: Case.now, waitingGrants: waiting)
            let own = Self.decide(one, inside: other, under: policy, moment: moment)
            #expect(own.answer == Answer(verdict: .pass, reason: .grant))
            let outer = Self.decide(other, inside: one, under: policy, moment: moment)
            #expect(outer.answer == Answer(verdict: .hold, reason: .alwaysAsk))
        }
    }

    @Test func `the end of one session ends no other's grant`() {
        let (one, other) = (Case.session(Self.one), Case.session(Self.other))
        let policy = Case.policy(scopes: [Self.holding], grants: [
            Case.grant("paste.example", id: 1, for: Self.granted(Self.one)),
            Case.grant("paste.example", id: 2, for: Self.granted(Self.other)),
        ])
        let moment = EvaluationMoment(time: Case.now, endedSessions: [Self.one])
        let live = Self.decide(other, inside: one, under: policy, moment: moment)
        #expect(live.answer == Answer(verdict: .pass, reason: .grant) && live.grant == TableFixture.grantID(2))
        let ended = Self.decide(one, inside: other, under: policy, moment: moment)
        #expect(ended.answer == Answer(verdict: .hold, reason: .alwaysAsk))
    }

    /// Two sessions around the flow's own, alike but for what names one of them. The flow's own session is let through
    /// by a rule for its project, which leaves the sessions around it to be asked.
    @Test func `what lets one session around a flow through does not let the next one through`() {
        let (own, named, next) = (TableFixture.root(pid: 63), Self.one, Self.other)
        let passing = Case.rule(Self.host, .pass, id: 1, for: Self.inProject)
        let rule = Case.policy(scopes: [Self.holding], rules: [
            passing,
            Case.rule(Self.host, .pass, id: 2, for: Self.ruled(named)),
        ])
        let grants = Case.policy(scopes: [Self.holding], rules: [passing], grants: [
            Case.grant("paste.example", for: Self.granted(named)),
        ])
        for policy in [rule, grants] {
            for around in [[named], [next], [named, next], [next, named]] {
                let session = Case.session(own, inside: around, project: Fixture.project)
                let outer = around.map { Case.session($0, project: TableFixture.otherProject) }
                let decision = Case.decide(
                    Self.site,
                    from: .session(session),
                    under: policy,
                    sessions: [session] + outer,
                    moment: EvaluationMoment(time: Case.now)
                )
                let isHeld = around.contains(next)
                let what = "\(around.map { $0 == next ? "next" : "named" }): \(decision.summary)"
                #expect(decision.verdict == (isHeld ? .hold : .pass), "\(what)")
                #expect(decision.outer?.root == (isHeld ? next : nil), "\(what)")
            }
        }
    }

    @Test func `the end of a session around a flow takes that session's grant and no other's`() {
        let (own, around) = (TableFixture.root(pid: 63), Self.one)
        let rule = Case.rule(Self.host, .pass, for: Self.inProject)
        let policy = Case.policy(scopes: [Self.holding], rules: [rule], grants: [
            Case.grant("paste.example", for: Self.granted(around)),
        ])
        let session = Case.session(own, inside: [around], project: Fixture.project)
        for (ended, verdict) in [(own, Verdict.pass), (around, .hold)] {
            let decision = Case.decide(
                Self.site,
                from: .session(session),
                under: policy,
                sessions: [session, Case.session(around, project: TableFixture.otherProject)],
                moment: EvaluationMoment(time: Case.now, endedSessions: [ended])
            )
            #expect(decision.verdict == verdict, "\(ended == own ? "own" : "around"): \(decision.summary)")
        }
    }

    // MARK: What names a project

    /// The bounds of both sessions are not fully known in the second round, so that each may be under any scope: their
    /// projects are known all the same, and tell their rules apart.
    @Test func `a rule for one project says nothing of the agent's session in another`() {
        let policy = Case.policy(rules: [Case.rule(Self.host, .stop, for: Self.inProject)])
        for isComplete in [true, false] {
            let inProject = Case.session(Self.one, project: Fixture.project, isComplete: isComplete)
            let elsewhere = Case.session(Self.other, project: TableFixture.otherProject, isComplete: isComplete)
            let third = Case.session(TableFixture.root(pid: 63), project: TableFixture.otherProject)
            let own = Self.decide(inProject, inside: elsewhere, under: policy)
            #expect(own.answer == Answer(verdict: .stop, reason: .rule) && own.outer == nil, "\(isComplete)")
            let outer = Self.decide(elsewhere, inside: inProject, under: policy)
            #expect(outer.outer == Decision.Outer(root: Self.one, reason: .rule), "\(isComplete)")
            #expect(Self.decide(elsewhere, inside: third, under: policy).verdict != .stop, "\(isComplete)")
        }
    }

    /// The same rule counts as certain for the session in its project and as a floor for the one whose project nobody
    /// knows, because the table lists that session with none or because it does not list it.
    @Test func `a rule for a project is certain for one session and only a floor for another`() {
        let subject = Self.inProject
        let known = Case.session(Self.one, project: Fixture.project)
        let passing = Case.policy(scopes: [Self.holding], rules: [Case.rule(Self.host, .pass, for: subject)])
        let noting = Case.policy(rules: [
            Case.rule(Self.host, .note, id: 1, for: subject),
            Case.rule(Self.host, .hold, id: 2, for: .actor(Fixture.agentActor)),
        ])
        let twin = Case.session(TableFixture.root(pid: 63), project: Fixture.project)
        let first = Self.decide(known, inside: twin, under: noting)
        #expect(first.answer == Answer(verdict: .note, reason: .rule) && first.isConfirmed)

        let listed = Case.session(Self.other, project: nil)
        let missing = Case.session(Self.other, project: Fixture.project)
        for (notKnown, left) in [(listed, nil), (missing, Self.other)] {
            // The session whose project is not known is not let through by it, inside or around the other.
            let outer = Self.decide(known, inside: notKnown, under: passing, missing: left)
            #expect(outer.verdict == .hold && outer.outer?.root == Self.other, "\(outer.summary)")
            let own = Self.decide(notKnown, inside: known, under: passing, missing: left)
            #expect(own.answer == Answer(verdict: .hold, reason: .alwaysAsk), "\(own.summary)")
            let second = Self.decide(notKnown, inside: known, under: noting, missing: left)
            #expect(second.answer == Answer(verdict: .hold, reason: .rule), "\(second.summary)")
            #expect(second.rule == TableFixture.ruleID(2), "\(second.summary)")
        }
    }
}
