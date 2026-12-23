// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Another account's flows over random tables (`docs/decisions.md` #62 a): no alert and no stop follows from one, and
/// nothing but another person's login is taken for one.
@Suite("Decisions: another account's flows")
struct DecisionOtherAccountTests {
    typealias Case = DecisionCase

    /// One limit, with nothing else in the policy that would hold the flow before it, and the reason it gives in Guard.
    struct Limit: CustomTestStringConvertible {
        let testDescription: String
        let reason: ReasonCode
        let policy: Policy

        /// Whether it stops flows in Watch too.
        var actsInWatch = false

        /// Whether it is a limit of the session around the flow's own.
        var isOuters = false
    }

    static let outer = TableFixture.root(pid: 50, agent: Fixture.otherAgent)
    static let ofAgent = RuleSubject.actor(Fixture.agentActor)

    static let limits = [
        Limit(
            testDescription: "a pause of the agent", reason: .pausedActor,
            policy: Case.policy(paused: [Fixture.agentActor]), actsInWatch: true
        ),
        Limit(
            testDescription: "a pause of all agents", reason: .pausedAllAgents,
            policy: Case.policy(allAgentsPaused: true), actsInWatch: true
        ),
        Limit(
            testDescription: "a Stop rule", reason: .rule,
            policy: Case.policy(rules: [Case.rule(.anywhere, .stop, for: ofAgent)]), actsInWatch: true
        ),
        Limit(
            testDescription: "a Hold rule", reason: .rule,
            policy: Case.policy(rules: [Case.rule(.anywhere, .hold, for: ofAgent)])
        ),
        Limit(
            testDescription: "a Note rule for everyone", reason: .rule,
            policy: Case.policy(rules: [Case.rule(.anywhere, .note)])
        ),
        Limit(
            testDescription: "Never", reason: .never,
            policy: Case.policy(scopes: [Case.scope(never: [.anywhere])])
        ),
        Limit(
            testDescription: "Always ask", reason: .alwaysAsk,
            policy: Case.policy(scopes: [Case.scope(alwaysAsk: [.anywhere])])
        ),
        Limit(
            testDescription: "a stop of what is new", reason: .onNewFloor,
            policy: Case.policy(scopes: [Case.scope(onNew: .stop)])
        ),
        Limit(
            testDescription: "a stop of what is new in a scope that reaches anywhere", reason: .inScopeNew,
            policy: Case.policy(scopes: [Case.scope(mayReach: [.anywhere], onNew: .stop)])
        ),
        Limit(testDescription: "the score", reason: .scored, policy: Case.policy(scopes: [Case.scope()])),
        Limit(
            testDescription: "a pause of the agent around it", reason: .outerSession,
            policy: Case.policy(paused: [Fixture.otherAgentActor]), actsInWatch: true, isOuters: true
        ),
        Limit(
            testDescription: "a Stop rule for the agent around it", reason: .outerSession,
            policy: Case.policy(rules: [Case.rule(.anywhere, .stop, for: .actor(Fixture.otherAgentActor))]),
            actsInWatch: true, isOuters: true
        ),
    ]

    /// Each limit is first shown to act on the same flow as the person's own.
    @Test(arguments: limits)
    func `a limit that acts on the person's own flow does nothing to another account's`(_ limit: Limit) {
        for mode in Mode.allCases where mode != .watch || limit.actsInWatch {
            for inside in limit.isOuters ? [[Self.outer]] : [[], [Self.outer]] {
                var policy = limit.policy
                policy.mode = mode
                let session = Case.session(inside: inside)
                let evaluator = Case.evaluator(policy, sessions: [session] + inside.map { Case.session($0) })
                var flow = SignalCase.flow(Fixture.named("new.example"), from: .session(session))
                let moment = EvaluationMoment(time: Case.now)
                let own = evaluator.evaluate(flow, facts: SignalCase.quiet, at: moment).decision
                #expect(own.verdict != .pass, "\(mode), inside \(inside.count)")
                if mode == .guard, inside.isEmpty || limit.isOuters {
                    #expect(own.reason == limit.reason)
                }
                flow.isOtherAccount = true
                let others = evaluator.evaluate(flow, facts: SignalCase.quiet, at: moment).decision
                let shown = Case.Answer(verdict: .pass, reason: .otherAccount)
                #expect(others.answer == shown && others.outer == nil, "\(mode), inside \(inside.count)")
                #expect(others.inGuard == (mode == .watch ? shown : nil), "\(mode), inside \(inside.count)")
            }
        }
    }

    @Test func `no table and no moment gives another account's flow anything but a Pass`() throws {
        try DecisionPropertyTests.eachDecision(200) { drawn, asked, signals, _ in
            var flow = asked.flow
            flow.isOtherAccount = true
            let decision = drawn.evaluator.decide(flow, signals, at: asked.moment)
            let shown = DecisionCase.Answer(verdict: .pass, reason: .otherAccount)
            #expect(decision.answer == shown && decision.outer == nil, "seed \(drawn.seed): \(asked)")
            #expect(decision.inGuard ?? shown == shown, "seed \(drawn.seed): \(asked)")
        }
    }

    static let person: UInt32 = 501
    static let userIDs: [Observed<UInt32>] = [
        .known(person), .known(502), .known(0), .known(65), .known(4_294_967_294), .unknown(.notReported),
    ]
    static let logins: [Observed<UInt32?>] = [
        .known(person), .known(502), .known(0), .known(nil), .unknown(.notReported), .unknown(.notReported),
    ]

    static func account(_ random: inout TableRandom) -> AccountKind {
        AccountKind(userID: random.pick(userIDs), login: random.pick(logins), personUserID: person)
    }

    /// The direction that matters more: whatever is not shown to be another person's is held to every limit.
    @Test func `the flow of anyone but another login, or in a session of anyone else's, is the person's own`() throws {
        var others = 0
        var kept = 0
        try DecisionPropertyTests.eachDecision(200) { drawn, asked, signals, decision in
            let program = Self.account(&drawn.random)
            var sessions: [AccountKind] = []
            for _ in drawn.evaluator.table.members(of: asked.flow.actor).compactMap(\.session) {
                sessions.append(Self.account(&drawn.random))
            }
            let areAllKnown = !drawn.random.chance(4)
            var flow = asked.flow
            flow.isOtherAccount = OtherAccountRule.isOtherAccount(
                program,
                sessions: sessions,
                sessionsAreAllKnown: areAllKnown
            )
            let isAnothers = areAllKnown && ([program] + sessions).allSatisfy { $0 == .anotherLogin }
            #expect(flow.isOtherAccount == isAnothers)
            guard !isAnothers else {
                others += 1
                return
            }
            let given = drawn.evaluator.decide(flow, signals, at: asked.moment)
            #expect(given == decision, "seed \(drawn.seed): \(program), \(sessions): \(asked)")
            kept += 1
        }
        #expect(others > 0 && kept > others)
    }
}
