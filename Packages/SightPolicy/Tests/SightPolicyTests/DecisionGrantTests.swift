// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which grants are live, whom they cover and what they answer (policy-engine §2 step 3).
@Suite("Decisions: grants")
struct DecisionGrantTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    static let granted = Answer(verdict: .pass, reason: .grant)
    static let site = Fixture.named("paste.example")

    static func decide(_ policy: Policy, _ moment: EvaluationMoment = EvaluationMoment(time: Case.now)) -> Decision {
        Case.decide(site, under: policy, moment: moment)
    }

    static func at(_ time: PolicyTime) -> EvaluationMoment {
        EvaluationMoment(time: time)
    }

    @Test func `a grant is live from its issue up to, not including, its expiry`() {
        let grant = Case.grant("paste.example")
        let times: [(PolicyTime, Bool)] = [
            (grant.issued.adding(microseconds: -1), false), (grant.issued, true),
            (grant.expires.adding(microseconds: -1), true), (grant.expires, false),
        ]
        for (time, isLive) in times {
            // In the table, and waiting to reach it.
            #expect((Self.decide(Case.policy(grants: [grant]), Self.at(time)).reason == .grant) == isLive)
            let waiting = EvaluationMoment(time: time, waitingGrants: [grant])
            #expect((Self.decide(Case.policy(), waiting).reason == .grant) == isLive)
        }
    }

    @Test func `a grant for a session, of either kind, is dead once the session has ended`() {
        for kind in Grant.Kind.allCases {
            let grant = Case.grant("paste.example", kind: kind)
            let ended = EvaluationMoment(time: Case.now, endedSessions: [TableFixture.root(pid: 3), Fixture.root])
            #expect(Self.decide(Case.policy(grants: [grant])).answer == Self.granted, "\(kind)")
            #expect(Self.decide(Case.policy(grants: [grant]), ended).reason == .scored, "\(kind)")
            let waiting = EvaluationMoment(time: Case.now, waitingGrants: [grant], endedSessions: [Fixture.root])
            #expect(Self.decide(Case.policy(), waiting).reason == .scored, "\(kind)")
        }
        // One for the agent outlives its sessions.
        let agents = Case.grant("paste.example", for: .actor(Fixture.agentActor))
        let ended = EvaluationMoment(time: Case.now, endedSessions: [Fixture.root])
        #expect(Self.decide(Case.policy(grants: [agents]), ended).answer == Self.granted)
    }

    /// A list too long to read may name any session, and a grant that outlived its session would let a flow through.
    @Test func `past the most ended sessions that are read no session's grant is live`() {
        let most = EvaluationMoment.endedSessionsRead
        let others = (0 ... most).map { TableFixture.root(pid: Int32(1000 + $0)) }
        let grant = Case.grant("paste.example")
        let cases: [([SessionRoot], Bool)] = [
            // At the most: every one is read, the last too.
            (Array(others.prefix(most)), true), (others.prefix(most - 1) + [Fixture.root], false),
            // One past it, none of them the grant's.
            (others, false),
        ]
        for (ended, isLive) in cases {
            let expected = isLive ? ReasonCode.grant : .scored
            let inTable = EvaluationMoment(time: Case.now, endedSessions: ended)
            #expect(Self.decide(Case.policy(grants: [grant]), inTable).reason == expected, "\(ended.count)")
            let waiting = EvaluationMoment(time: Case.now, waitingGrants: [grant], endedSessions: ended)
            #expect(Self.decide(Case.policy(), waiting).reason == expected, "\(ended.count)")
        }
        // One for the agent does not turn on them.
        let agents = Case.grant("paste.example", for: .actor(Fixture.agentActor))
        let past = EvaluationMoment(time: Case.now, endedSessions: others)
        #expect(Self.decide(Case.policy(grants: [agents]), past).answer == Self.granted)
    }

    @Test func `a grant covers its own session or actor and nobody else's`() throws {
        let others: [Grant.Subject] = try [
            .session(root: TableFixture.root(pid: 3)), .actor(Fixture.otherAgentActor),
            .actor(TableFixture.appActor), .actor(.system),
        ]
        for subject in others {
            let grant = Case.grant("paste.example", for: subject)
            #expect(Self.decide(Case.policy(grants: [grant])).reason == .scored, "\(subject)")
            let waiting = EvaluationMoment(time: Case.now, waitingGrants: [grant])
            #expect(Self.decide(Case.policy(), waiting).reason == .scored, "\(subject)")
        }
    }

    @Test func `a grant needs an outbound flow and a name tied to the address`() {
        let policy = Case.policy(grants: [Case.grant("paste.example")])
        let names = [Fixture.name("paste.example")]
        let not: [FlowDestination] = [
            Fixture.destination([Fixture.name("paste.example", .tlsClientHello)]),
            Fixture.destination([Fixture.name("paste.example", .dnsAnswer)]),
            Fixture.destination([Fixture.name("www.paste.example")]),
            Fixture.destination(names, direction: .known(.inbound)),
            Fixture.destination(names, direction: .unknown(.notReported)),
        ]
        #expect(Case.decide(Fixture.destination(names), under: policy).answer == Self.granted)
        // The name is enough: the port and the address say nothing against it.
        #expect(Case.decide(Fixture.destination(names, address: nil), under: policy).answer == Self.granted)
        for destination in not {
            #expect(Case.decide(destination, under: policy).reason != .grant, "\(destination)")
        }
    }

    @Test func `a session's grant is named before its agent's, and the table's before one that waits`() {
        let session = Case.grant("paste.example", id: 4)
        let agent = Case.grant("paste.example", id: 3, for: .actor(Fixture.agentActor))
        let waitingForSession = Case.grant("paste.example", id: 2)
        let waitingForAgent = Case.grant("paste.example", id: 1, for: .actor(Fixture.agentActor))
        func named(_ table: [Grant], _ waiting: [Grant]) -> GrantID? {
            Self.decide(
                Case.policy(grants: table),
                EvaluationMoment(time: Case.now, waitingGrants: waiting)
            ).grant
        }
        let waiting = [waitingForAgent, waitingForSession]
        #expect(named([agent, session], waiting) == session.id)
        #expect(named([agent], waiting) == waitingForSession.id)
        #expect(named([agent], [waitingForAgent]) == agent.id)
        #expect(named([], [waitingForAgent]) == waitingForAgent.id)
    }

    @Test func `of the grants that wait the first 64 are read`() {
        let other = (0 ..< EvaluationMoment.waitingGrantsRead).map { Case.grant("other.example", id: $0) }
        let grant = Case.grant("paste.example", id: 100)
        func reason(_ waiting: [Grant]) -> ReasonCode {
            Self.decide(Case.policy(), EvaluationMoment(time: Case.now, waitingGrants: waiting)).reason
        }
        #expect(EvaluationMoment.waitingGrantsRead == 64)
        #expect(reason(other.dropLast() + [grant]) == .grant)
        #expect(reason(other + [grant]) == .scored)
    }

    // MARK: What a grant answers

    @Test func `a grant answers every Hold, leaves a Note and never lifts a Stop`() {
        let host = Case.host("paste.example")
        let claimed = Case.host("claimed.example")
        let subjects: [RuleSubject] = [Fixture.sessionSubject, .actor(Fixture.agentActor), .everyone]
        let site = Fixture.destination([Fixture.name("paste.example"), Fixture.name("claimed.example", .dnsAnswer)])
        for kind in Grant.Kind.allCases {
            let grants = [Case.grant("paste.example", kind: kind)]
            for subject in subjects {
                // By a rule that decides and by one that is only a floor.
                let rows: [(Rule, Answer)] = [
                    (Case.rule(host, .hold, for: subject), Self.granted),
                    (Case.rule(claimed, .hold, for: subject), Self.granted),
                    (Case.rule(host, .note, for: subject), Answer(verdict: .note, reason: .rule)),
                    (Case.rule(claimed, .note, for: subject), Answer(verdict: .note, reason: .rule)),
                    (Case.rule(host, .stop, for: subject), Answer(verdict: .stop, reason: .rule)),
                    (Case.rule(claimed, .stop, for: subject), Answer(verdict: .stop, reason: .rule)),
                    (Case.rule(host, .pass, for: subject), Answer(verdict: .pass, reason: .rule)),
                    (Case.rule(claimed, .pass, for: subject), Self.granted),
                ]
                for (rule, answer) in rows {
                    let policy = Case.policy(rules: [rule], grants: grants)
                    #expect(Case.decide(site, under: policy).answer == answer, "\(rule)")
                }
            }
            let paused = Case.policy(grants: grants, paused: [Fixture.agentActor])
            #expect(Case.decide(site, under: paused).answer == Answer(verdict: .stop, reason: .pausedActor))
        }
    }

    /// The fault: a grant that answers the Hold that decides takes a floor met before it along.
    @Test func `a Note a claimed name met before a Hold stands when a grant answers the Hold`() {
        let rules = [
            Case.rule(Case.host("claimed.example"), .note, id: 1, for: .actor(Fixture.agentActor)),
            Case.rule(.anywhere, .hold, id: 2, for: .actor(Fixture.agentActor)),
        ]
        let site = Fixture.destination([Fixture.name("paste.example"), Fixture.name("claimed.example", .dnsAnswer)])
        let decision = Case.decide(site, under: Case.policy(rules: rules, grants: [Case.grant("paste.example")]))
        #expect(decision.answer == Answer(verdict: .note, reason: .rule) && decision.rule == TableFixture.ruleID(1))
    }

    @Test func `a grant answers a scope's Hold whether its entry matches the name or a claim, and its Never too`() {
        let site = Fixture.destination([Fixture.name("paste.example"), Fixture.name("claimed.example", .dnsAnswer)])
        for target in [Case.host("paste.example"), Case.host("claimed.example")] {
            for scope in [Case.scope(alwaysAsk: [target]), Case.scope(never: [target]), Case.scope(onNew: .stop)] {
                let policy = Case.policy(scopes: [scope], grants: [Case.grant("paste.example")])
                #expect(Case.decide(site, under: policy).answer == Self.granted)
            }
        }
    }

    @Test func `macOS on doubtful ground gets no grant`() {
        let policy = Case.policy(
            scopes: [Case.scope(owner: .system, onNew: .hold)],
            grants: [Case.grant("paste.example", for: .actor(.system))]
        )
        #expect(Case.decide(Self.site, from: .system(strength: .observed), under: policy).answer == Self.granted)
        for strength in AttributionStrength.allCases where strength != .observed {
            let decision = Case.decide(Self.site, from: .system(strength: strength), under: policy)
            #expect(decision.verdict == .hold, "\(strength)")
        }
    }
}
