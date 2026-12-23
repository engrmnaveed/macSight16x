// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which rule answers, and the one exception to "first match wins": a match that is only a floor (policy-engine §2).
@Suite("Decisions: rules and floors")
struct DecisionRuleTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    /// The rule that answered, by the number it was made with.
    static func rule(of rules: [Rule], for destination: FlowDestination) -> RuleID? {
        // Listed one way and the other, the answer is the same.
        let decision = Case.decide(destination, under: Case.policy(rules: rules))
        #expect(Case.decide(destination, under: Case.policy(rules: rules.reversed())) == decision)
        #expect(decision.reason == .rule)
        return decision.rule
    }

    // MARK: Order

    @Test func `the narrower subject answers first, though the wider rule is stricter and narrower otherwise`() {
        let host = Case.host("api.code.example")
        let subjects: [RuleSubject] = [
            Fixture.sessionSubject, Fixture.projectSubject, .actor(Fixture.agentActor), .everyone,
        ]
        for (place, subject) in subjects.enumerated().dropLast() {
            let narrower = Case.rule(.anywhere, .pass, id: 1, for: subject)
            for wider in subjects[(place + 1)...] {
                let rules = [narrower, Case.rule(host, .stop, id: 2, for: wider)]
                #expect(Self.rule(of: rules, for: Fixture.named("api.code.example")) == TableFixture.ruleID(1))
            }
        }
    }

    @Test func `for one subject the narrower destination answers first, though the wider rule is stricter`() throws {
        // Every one of these matches the flow.
        let targets: [[ScopeEntry.Target]] = try [
            [Case.host("git.code.example"), .address(Fixture.documentationAddress)],
            [.domain(Fixture.domain("code.example")), .range(Address.range("192.0.2.0/24"))],
            [.category(.codeHosting), .service(ServiceKey("example-code-host"))],
            [.anywhere],
        ]
        for (place, narrow) in targets.enumerated().dropLast() {
            for (target, wide) in narrow.flatMap({ one in targets[(place + 1)...].joined().map { (one, $0) } }) {
                let rules = [Case.rule(target, .pass, id: 1), Case.rule(wide, .stop, id: 2)]
                let answered = Self.rule(of: rules, for: Fixture.named("git.code.example"))
                #expect(answered == TableFixture.ruleID(1), "\(target) before \(wide)")
            }
        }
    }

    @Test func `for one subject and destination the stricter verdict answers first, and then the lower identifier`() {
        let flow = Fixture.named("some.example")
        let verdicts: [Verdict] = [.stop, .hold, .note, .pass]
        for (place, strict) in verdicts.enumerated().dropLast() {
            for loose in verdicts[(place + 1)...] {
                let rules = [
                    Case.rule(Case.host("some.example"), loose, id: 1),
                    Case.rule(Case.host("some.example"), strict, id: 2),
                ]
                #expect(Self.rule(of: rules, for: flow) == TableFixture.ruleID(2), "\(strict) before \(loose)")
            }
        }
        let twins = (1 ... 3).map { Case.rule(Case.host("some.example"), .note, id: $0) }
        #expect(Self.rule(of: twins, for: flow) == TableFixture.ruleID(1))
    }

    @Test func `a rule for another session, project, agent or app says nothing`() throws {
        let others: [RuleSubject] = try [
            .session(root: TableFixture.root(pid: 9)),
            .agentInProject(agent: Fixture.agent, project: TableFixture.otherProject),
            .agentInProject(agent: Fixture.otherAgent, project: Fixture.project),
            .actor(Fixture.otherAgentActor), .actor(TableFixture.appActor), .actor(.system),
        ]
        for subject in others {
            let policy = Case.policy(rules: [Case.rule(.anywhere, .stop, for: subject)])
            #expect(Case.decide(Fixture.named("code.example"), under: policy).reason == .inScope, "\(subject)")
        }
    }

    // MARK: Floors

    static let claiming = Fixture.destination(
        [Fixture.name("code.example", .tlsClientHello)],
        address: Address.v4("203.0.113.7")
    )

    /// policy-engine §2's worked example.
    @Test func `a claimed name's Hold does not end the evaluation, and a Stop behind it decides`() {
        let agent = RuleSubject.actor(Fixture.agentActor)
        let rules = [
            Case.rule(Case.host("code.example"), .hold, id: 1, for: agent),
            Case.rule(.range(Address.range("203.0.113.0/24")), .stop, id: 2, for: agent),
        ]
        let claimed = Case.decide(Self.claiming, under: Case.policy(rules: rules))
        #expect(claimed.answer == Answer(verdict: .stop, reason: .rule))
        #expect(claimed.rule == TableFixture.ruleID(2) && claimed.isConfirmed)
        let own = Fixture.destination([Fixture.name("code.example")], address: Address.v4("203.0.113.7"))
        let bound = Case.decide(own, under: Case.policy(rules: rules))
        #expect(bound.answer == Answer(verdict: .hold, reason: .rule))
        #expect(bound.rule == TableFixture.ruleID(1) && bound.isConfirmed)
    }

    /// The same example with a grant for the address: it answers the Hold in both, and leaves the Stop.
    @Test func `a grant answers a Hold rule the same with a claimed name as with a bound one`() throws {
        let agent = RuleSubject.actor(Fixture.agentActor)
        let hold = Case.rule(Case.host("code.example"), .hold, id: 1, for: agent)
        let stop = Case.rule(.range(Address.range("203.0.113.0/24")), .stop, id: 2, for: agent)
        let grant = try Grant(
            id: TableFixture.grantID(1),
            subject: .actor(Fixture.agentActor),
            destination: .address(Address.v4("203.0.113.7")),
            kind: .untilTime,
            issued: TableFixture.issued,
            expires: TableFixture.issued.adding(microseconds: 3_600_000_000)
        )
        let own = Fixture.destination([Fixture.name("code.example")], address: Address.v4("203.0.113.7"))
        for destination in [Self.claiming, own] {
            let granted = Case.decide(destination, under: Case.policy(rules: [hold], grants: [grant]))
            #expect(granted.answer == Answer(verdict: .pass, reason: .grant))
        }
        // The Stop is reached only past a Hold that is a floor: the grant answers one that decides.
        let policy = Case.policy(rules: [hold, stop], grants: [grant])
        #expect(Case.decide(Self.claiming, under: policy).answer == Answer(verdict: .stop, reason: .rule))
        #expect(Case.decide(own, under: policy).answer == Answer(verdict: .pass, reason: .grant))
    }

    @Test func `the strictest floor stands where what follows is no stricter, and is said to be a claim`() {
        let floor = Case.rule(Case.host("code.example"), .hold, id: 1)
        // Nothing else but the score, which for an app with no scope is not asked.
        let app = Case.decide(Self.claiming, from: SignalCase.app, under: Case.policy(rules: [floor]))
        #expect(app.answer == Answer(verdict: .hold, reason: .rule))
        #expect(app.rule == TableFixture.ruleID(1) && !app.isConfirmed)
        // A looser rule behind it decides, and the floor still stands.
        let pass = Case.rule(.anywhere, .pass, id: 2)
        let passed = Case.decide(Self.claiming, under: Case.policy(rules: [floor, pass]))
        #expect(passed.rule == TableFixture.ruleID(1) && passed.verdict == .hold)
        // Two floors: the stricter, wherever it stands.
        let note = Case.rule(Case.host("code.example"), .note, id: 3, for: .actor(TableFixture.appActor))
        let both = Case.decide(Self.claiming, from: SignalCase.app, under: Case.policy(rules: [note, floor]))
        #expect(both.rule == TableFixture.ruleID(1))
    }

    @Test func `a claimed name never passes a rule and always meets a Stop`() {
        let pass = Case.decide(Self.claiming, under: Case.policy(rules: [Case.rule(Case.host("code.example"), .pass)]))
        #expect(pass.reason == .scored)
        let stop = Case.decide(Self.claiming, under: Case.policy(rules: [Case.rule(Case.host("code.example"), .stop)]))
        #expect(stop.answer == Answer(verdict: .stop, reason: .rule) && !stop.isConfirmed)
    }

    @Test func `a floor of a rule goes on into the scope's lists, Lockdown and the score`() {
        let note = Case.rule(Case.host("code.example"), .note)
        let block = ScopeEntry.Target.range(Address.range("203.0.113.0/24"))
        let rows: [(Scope, Answer)] = [
            (Case.scope(never: [block]), Answer(verdict: .stop, reason: .never)),
            (Case.scope(alwaysAsk: [block]), Answer(verdict: .hold, reason: .alwaysAsk)),
            (Case.scope(mayReach: [block]), Answer(verdict: .note, reason: .rule)),
            (Case.scope(), Answer(verdict: .hold, reason: .scored)),
        ]
        for (scope, answer) in rows {
            let decision = Case.decide(Self.claiming, under: Case.policy(scopes: [scope], rules: [note]))
            #expect(decision.answer == answer)
        }
        let lockdown = Case.decide(Self.claiming, under: Case.policy(.lockdown, scopes: [Case.scope()], rules: [note]))
        #expect(lockdown.answer == Answer(verdict: .stop, reason: .lockdown))
    }

    @Test func `an Always ask entry met by a claimed name is a floor under a May reach entry`() {
        let scope = Case.scope(
            alwaysAsk: [Case.host("code.example")],
            mayReach: [.range(Address.range("203.0.113.0/24"))]
        )
        let decision = Case.decide(Self.claiming, under: Case.policy(scopes: [scope]))
        #expect(decision.answer == Answer(verdict: .hold, reason: .alwaysAsk) && !decision.isConfirmed)
    }

    @Test func `the floor rule keeps the strictest floor and the first of equals`() {
        func finding(_ verdict: Verdict, _ id: Int) -> Finding {
            Finding(verdict: verdict, reason: .rule, rule: TableFixture.ruleID(id))
        }
        var floors = FloorRule()
        #expect(floors.settle(finding(.pass, 0)) == finding(.pass, 0))
        #expect(floors.meet(finding(.note, 1), as: .floor) == nil)
        #expect(floors.meet(finding(.note, 2), as: .floor) == nil)
        #expect(floors.settle(finding(.pass, 0)) == finding(.note, 1))
        // The answer stands against a floor of the same verdict.
        #expect(floors.settle(finding(.note, 0)) == finding(.note, 0))
        #expect(floors.meet(finding(.hold, 3), as: .floor) == nil)
        #expect(floors.meet(finding(.note, 4), as: .floor) == nil)
        #expect(floors.meet(finding(.pass, 0), as: .decides) == finding(.hold, 3))
        #expect(floors.meet(finding(.stop, 0), as: .decides) == finding(.stop, 0))
        // Of two Holds the person's own is named, whichever says it, and never the score's in its place.
        #expect(floors.settle(finding(.hold, 0)) == finding(.hold, 0))
        for reason in [ReasonCode.scored, .onNewFloor, .inScopeNew, .destinationNotKnown] {
            #expect(floors.settle(Finding(verdict: .hold, reason: reason)) == finding(.hold, 3))
            #expect(floors.settle(Finding(verdict: .stop, reason: reason)).verdict == .stop)
        }
    }

    @Test func `one finding outweighs another by its verdict, and of two Holds only what was asked for does`() {
        let asked: [ReasonCode] = [.rule, .alwaysAsk]
        let judged: [ReasonCode] = [.scored, .onNewFloor, .inScopeNew, .noScope, .destinationNotKnown]
        let findings = (asked + judged).flatMap { reason in
            Verdict.allCases.map { Finding(verdict: $0, reason: reason) }
        }
        for one in findings {
            for other in findings {
                let isTheOneAskedFor = one.verdict == .hold && other.verdict == .hold
                    && asked.contains(one.reason) && judged.contains(other.reason)
                let expected = one.verdict.rank > other.verdict.rank || isTheOneAskedFor
                #expect(one.outweighs(other) == expected, "\(one), \(other)")
            }
        }
    }
}
