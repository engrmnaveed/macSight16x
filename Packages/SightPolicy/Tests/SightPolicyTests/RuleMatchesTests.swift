// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the rules of one kind of subject say of a flow: which floor stands, which rule decides, and what a grant
/// leaves of them.
@Suite("Rule matches")
struct RuleMatchesTests {
    typealias Case = DecisionCase

    static let one = TableFixture.root(pid: 61)
    static let other = TableFixture.root(pid: 62)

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

    static let host = Case.host("paste.example")
    static let hostA = Case.host("a.example")
    static let hostB = Case.host("b.example")
    static let domainA = ScopeEntry.Target.domain(Fixture.domain("a.example"))
    static let domainB = ScopeEntry.Target.domain(Fixture.domain("b.example"))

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
            let session = Case.session(RuleMatchesTests.one, inside: [RuleMatchesTests.other])
            let evaluator = Case.evaluator(Case.policy(rules: rules.enumerated().map { place, rule in
                Case.rule(rule.target, rule.verdict, id: place + 1, for: subject)
            }, grants: grants), sessions: [session, Case.session(RuleMatchesTests.other)])
            #expect(evaluator.table.rules.map(\.id) == rules.indices.map { TableFixture.ruleID($0 + 1).rawValue })
            let flow = SignalCase.flow(RuleMatchesTests.claiming, from: .session(session))
            let decision = evaluator.decide(
                flow,
                evaluator.signals(for: flow, facts: SignalCase.quiet),
                at: EvaluationMoment(time: Case.now)
            )
            #expect(decision.verdict == verdict, "\(rules), \(subject): \(decision.summary)")
            #expect(decision.rule == answering.map { TableFixture.ruleID($0) }, "\(rules): \(decision.summary)")
        }
    }

    @Test(arguments: subjects)
    func `of floors the first of the strictest stands, and none after the rule that decides`(_ subject: RuleSubject) {
        let groups = [
            Group([(Self.hostA, .hold), (Self.hostB, .hold), (.anywhere, .pass)], .hold, by: 1),
            // The rules for everyone are looked up by the flow's names, in the order of the names and not of the rules.
            Group([(Self.hostB, .hold), (Self.hostA, .hold), (.anywhere, .pass)], .hold, by: 1),
            Group([(Self.hostB, .note), (Self.hostA, .note), (.anywhere, .pass)], .note, by: 1),
            Group([(Self.hostA, .note), (Self.domainB, .hold), (.anywhere, .pass)], .hold, by: 2),
            Group([(Self.hostA, .hold), (Self.domainB, .note), (.anywhere, .pass)], .hold, by: 1),
            Group([(Self.hostA, .note), (Self.hostB, .note), (.anywhere, .pass)], .note, by: 1),
            Group([(Self.hostA, .note), (Self.hostB, .note), (.anywhere, .hold)], .hold, by: 3),
            Group([(Self.hostA, .stop), (Self.hostB, .hold), (.anywhere, .pass)], .stop, by: 1),
            // What stands after the rule that decides is never reached, floor or not.
            Group([(Self.host, .pass), (Self.domainA, .hold), (.anywhere, .stop)], .pass, by: 1),
            Group([(Self.host, .pass), (Self.domainA, .note), (.anywhere, .stop)], .pass, by: 1),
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
        let seeds = FuzzRun(defaultCount: 2000).seeds
        for seed in seeds {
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
                ? .actor(Fixture.agentActor) : DecisionSharingTests.granted(random.pick([Self.one, Self.other]))
            let policy = Case.policy(
                random.chance(3) ? .watch : .guard,
                scopes: random.chance(2) ? [Case.scope(alwaysAsk: [.anywhere])] : [],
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
        // A run of a few seeds may meet none.
        #expect(both > 0 || seeds.count < 2000)
    }
}
