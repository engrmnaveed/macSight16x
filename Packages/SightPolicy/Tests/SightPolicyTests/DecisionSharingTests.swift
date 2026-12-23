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

    /// The decision on a flow of `inner`, started inside `outer`, both of one agent and known to the table.
    static func decide(
        _ inner: FlowSession,
        inside outer: FlowSession,
        under policy: Policy,
        _ destination: FlowDestination = site,
        moment: EvaluationMoment = EvaluationMoment(time: Case.now)
    ) -> Decision {
        let session = try! FlowSession(
            root: inner.root,
            kind: inner.kind,
            chain: SessionChain(sessions: [outer.root], leftOut: 0, isComplete: inner.chain.isComplete),
            project: inner.project
        )
        return Case.decide(
            destination,
            from: .session(session),
            under: policy,
            sessions: [session, outer],
            moment: moment
        )
    }

    // MARK: What names one session

    @Test func `a rule that names one session says nothing of another of the same agent`() {
        let (one, other) = (Case.session(Self.one), Case.session(Self.other))
        let subject = try! RuleSubject.session(root: Self.one)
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
        let grant = Case.grant("paste.example", for: try! .session(root: Self.one))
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
            Case.grant("paste.example", id: 1, for: try! .session(root: Self.one)),
            Case.grant("paste.example", id: 2, for: try! .session(root: Self.other)),
        ])
        let moment = EvaluationMoment(time: Case.now, endedSessions: [Self.one])
        let live = Self.decide(other, inside: one, under: policy, moment: moment)
        #expect(live.answer == Answer(verdict: .pass, reason: .grant) && live.grant == TableFixture.grantID(2))
        let ended = Self.decide(one, inside: other, under: policy, moment: moment)
        #expect(ended.answer == Answer(verdict: .hold, reason: .alwaysAsk))
    }

    // MARK: What names a project

    /// The bounds of both sessions are not fully known in the second round, so that each may be under any scope: their
    /// projects are known all the same, and tell their rules apart.
    @Test func `a rule for one project says nothing of the agent's session in another`() {
        let rule = Case.rule(Self.host, .stop, for: try! .agentInProject(
            agent: Fixture.agent,
            project: Fixture.project
        ))
        let policy = Case.policy(rules: [rule])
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
    /// knows.
    @Test func `a rule for a project is certain for one session and only a floor for another`() {
        let subject = try! RuleSubject.agentInProject(agent: Fixture.agent, project: Fixture.project)
        let known = Case.session(Self.one, project: Fixture.project)
        let notKnown = Case.session(Self.other, project: nil)
        let passing = Case.policy(scopes: [Self.holding], rules: [Case.rule(Self.host, .pass, for: subject)])
        // The session whose project is not known is not let through by it, inside or around the other.
        #expect(Self.decide(known, inside: notKnown, under: passing).outer?.root == Self.other)
        #expect(Self.decide(notKnown, inside: known, under: passing).answer == Answer(
            verdict: .hold,
            reason: .alwaysAsk
        ))

        let noting = Case.policy(rules: [
            Case.rule(Self.host, .note, id: 1, for: subject),
            Case.rule(Self.host, .hold, id: 2, for: .actor(Fixture.agentActor)),
        ])
        let twin = Case.session(TableFixture.root(pid: 63), project: Fixture.project)
        let first = Self.decide(known, inside: twin, under: noting)
        #expect(first.answer == Answer(verdict: .note, reason: .rule) && first.isConfirmed)
        let second = Self.decide(notKnown, inside: known, under: noting)
        #expect(second.answer == Answer(verdict: .hold, reason: .rule) && second.rule == TableFixture.ruleID(2))
    }

    // MARK: What one group of rules says

    /// Rules of each kind of subject, which are gone through apart.
    static let subjects: [RuleSubject] = [
        try! .session(root: one),
        try! .agentInProject(agent: Fixture.agent, project: Fixture.project),
        .actor(Fixture.agentActor),
        .everyone,
    ]

    /// Known by one name, and claimed to be two others: a match on those is a floor, but for a Stop.
    static let claiming = Fixture.destination(
        [Fixture.name("paste.example")] + ["a", "b"].map { Fixture.name("\($0).example", .dnsAnswer) }
    )

    /// Rules in the order they are applied in, a host before a domain before anywhere, and which of them gives the
    /// answer, counted from 1; `nil` where none does.
    struct Group {
        let rules: [(target: ScopeEntry.Target, verdict: Verdict)]
        let verdict: Verdict
        let answering: Int?

        init(_ rules: [(ScopeEntry.Target, Verdict)], _ verdict: Verdict, by answering: Int?) {
            self.rules = rules.map { (target: $0.0, verdict: $0.1) }
            self.verdict = verdict
            self.answering = answering
        }

        /// Checks what a flow of one session inside another of the same agent gets, both in one project.
        func check(for subject: RuleSubject, grants: [Grant] = []) {
            let session = Case.session(DecisionSharingTests.one, inside: [DecisionSharingTests.other])
            let evaluator = Case.evaluator(Case.policy(rules: rules.enumerated().map { place, rule in
                Case.rule(rule.target, rule.verdict, id: place + 1, for: subject)
            }, grants: grants), sessions: [session, Case.session(DecisionSharingTests.other)])
            #expect(evaluator.table.rules.map(\.id) == rules.indices.map { TableFixture.ruleID($0 + 1).rawValue })
            let flow = SignalCase.flow(DecisionSharingTests.claiming, from: .session(session))
            let decision = evaluator.decide(
                flow,
                evaluator.signals(for: flow, facts: SignalCase.quiet),
                at: EvaluationMoment(time: Case.now)
            )
            #expect(decision.verdict == verdict, "\(rules), \(subject): \(decision.summary)")
            #expect(decision.rule == answering.map { TableFixture.ruleID($0) }, "\(rules): \(decision.summary)")
        }
    }

    static let hostA = Case.host("a.example")
    static let hostB = Case.host("b.example")
    static let domainA = ScopeEntry.Target.domain(Fixture.domain("a.example"))
    static let domainB = ScopeEntry.Target.domain(Fixture.domain("b.example"))

    @Test(arguments: subjects)
    func `of floors the first of the strictest stands, and none after the rule that decides`(_ subject: RuleSubject) {
        let groups = [
            Group([(Self.hostA, .hold), (Self.hostB, .hold), (.anywhere, .pass)], .hold, by: 1),
            Group([(Self.hostA, .note), (Self.domainB, .hold), (.anywhere, .pass)], .hold, by: 2),
            Group([(Self.hostA, .hold), (Self.domainB, .note), (.anywhere, .pass)], .hold, by: 1),
            Group([(Self.hostA, .note), (Self.hostB, .note), (.anywhere, .pass)], .note, by: 1),
            Group([(Self.hostA, .note), (Self.hostB, .note), (.anywhere, .hold)], .hold, by: 3),
            Group([(Self.hostA, .stop), (Self.hostB, .hold), (.anywhere, .pass)], .stop, by: 1),
            // What stands after the rule that decides is never reached, floor or not.
            Group([(Self.host, .pass), (Self.domainA, .hold), (.anywhere, .stop)], .pass, by: 1),
            Group([(Self.hostA, .note), (Self.host, .pass), (Self.domainB, .hold), (.anywhere, .stop)], .note, by: 1),
        ]
        for group in groups {
            group.check(for: subject)
        }
    }

    @Test(arguments: subjects)
    func `a grant answers every Hold of a group, and the first Note among them stands`(_ subject: RuleSubject) {
        let grants = [Case.grant("paste.example", for: .actor(Fixture.agentActor))]
        let groups = [
            Group([(Self.hostA, .hold), (Self.domainA, .note), (Self.domainB, .note)], .note, by: 2),
            Group([(Self.hostA, .hold), (Self.domainB, .note), (.anywhere, .hold)], .note, by: 2),
            Group([(Self.hostA, .hold), (Self.hostB, .hold), (.anywhere, .hold)], .pass, by: nil),
        ]
        for group in groups {
            group.check(for: subject, grants: grants)
        }
    }

    /// Random rules on the flow's own names, most for one kind of subject, so that floors of both kinds and a rule that
    /// decides meet in one group in every order.
    @Test func `rules on the names a flow has answer as a plain reading of them does`() {
        let targets = [Self.hostA, Self.hostB, Self.host, Self.domainA, Self.domainB, .anywhere]
        let session = Case.session(Self.one, inside: [Self.other])
        let flow = SignalCase.flow(Self.claiming, from: .session(session))
        var both = 0
        for seed in FuzzRun(defaultCount: 2000).seeds {
            var random = TableRandom(seed: seed)
            let subject = random.pick(Self.subjects)
            let rules = (0 ..< 3 + random.below(5)).map { id in
                Case.rule(
                    random.pick(targets),
                    random.pick(Verdict.allCases),
                    id: id,
                    for: random.chance(4) ? random.pick(Self.subjects) : subject
                )
            }
            let granted: Grant.Subject = random.chance(2)
                ? .actor(Fixture.agentActor) : try! .session(root: random.pick([Self.one, Self.other]))
            let policy = Case.policy(
                random.chance(3) ? .watch : .guard,
                scopes: random.chance(2) ? [Self.holding] : [],
                rules: rules,
                grants: random.chance(3) ? [Case.grant("paste.example", for: granted)] : []
            )
            let table = Case.table(policy, sessions: [session, Case.session(Self.other)])
            let evaluator = PolicyEvaluator(table)
            let signals = evaluator.signals(for: flow, facts: SignalCase.quiet)
            let moment = EvaluationMoment(time: Case.now)
            let decision = evaluator.decide(flow, signals, at: moment)
            let plain = TableReference(table).decide(flow, signals, at: moment)
            #expect(decision == plain, "seed \(seed): \(decision.summary), and by the reference \(plain.summary)")
            let matches = evaluator.matchesForEveryone(evaluator.keys(of: Self.claiming))
            both += matches.noteFloor != nil && matches.holdFloor != nil ? 1 : 0
        }
        #expect(both > 0)
    }
}
