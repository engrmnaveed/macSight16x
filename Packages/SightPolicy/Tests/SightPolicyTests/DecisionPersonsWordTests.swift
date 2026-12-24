// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which flows go through whatever the person kept stopped before: `Decision.outweighsKeepStopped` (policy-engine §6).
@Suite("Decisions: what is the person's own word")
struct DecisionPersonsWordTests {
    typealias Case = DecisionCase

    /// A flow to `kept.example`, and what is said of it.
    struct One: CustomTestStringConvertible {
        let testDescription: String
        let policy: Policy
        var destination = KeptStopClaimTests.kept
        var actor = KeptStopClaimTests.session
        var moment = EvaluationMoment(time: Case.now)
        var isOtherAccount = false
        /// The sessions the table knows.
        var sessions = [Case.session()]
        let answer: Case.Answer
        let isWord: Bool

        var decision: Decision {
            var flow = SignalCase.flow(destination, from: actor)
            flow.isOtherAccount = isOtherAccount
            return Case.evaluator(policy, sessions: sessions).decide(flow, Case.signals(score: 0), at: moment)
        }
    }

    static let host = Case.host("kept.example")
    static let noted = Case.rule(Case.host("noted.example"), .note)
    static let system = Case.scope(owner: .system, mayReach: [host])
    /// A scope that a flow in it is noted in by its setting for something new.
    static let floor = Case.scope(onNew: .note)
    static let noteAll = Case.rule(.anywhere, .note)
    /// A session inside one of another agent.
    static let insideOther = FlowActor.session(
        Case.session(inside: [TableFixture.root(pid: 9, agent: Fixture.otherAgent)])
    )

    static let word: [One] = [
        One(
            testDescription: "a rule that passes", policy: Case.policy(rules: [Case.rule(host, .pass)]),
            answer: Case.Answer(verdict: .pass, reason: .rule), isWord: true
        ),
        One(
            testDescription: "a rule that notes", policy: Case.policy(rules: [Case.rule(host, .note)]),
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: true
        ),
        One(
            testDescription: "an entry in May reach", policy: Case.policy(scopes: [Case.scope(mayReach: [host])]),
            answer: Case.Answer(verdict: .pass, reason: .inScope), isWord: true
        ),
        One(
            testDescription: "an entry, with a floor above it",
            policy: Case.policy(scopes: [Case.scope(mayReach: [KeptStopClaimTests.block])], rules: [noted]),
            destination: KeptStopClaimTests.claiming(),
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: true
        ),
        One(
            testDescription: "a rule for everyone, that notes the session around it as well",
            policy: Case.policy(rules: [noteAll]), actor: insideOther,
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: true
        ),
        One(
            testDescription: "Watch", policy: Case.policy(.watch, scopes: [floor]),
            answer: Case.Answer(verdict: .pass, reason: .watch), isWord: true
        ),
        One(
            testDescription: "another person's flow", policy: Case.policy(scopes: [floor]), isOtherAccount: true,
            answer: Case.Answer(verdict: .pass, reason: .otherAccount), isWord: true
        ),
        One(
            testDescription: "an entry of macOS's, for a flow that is surely macOS's",
            policy: Case.policy(scopes: [system]), actor: .system(strength: .observed),
            answer: Case.Answer(verdict: .pass, reason: .inScope), isWord: true
        ),
    ]

    static let noWord: [One] = [
        One(
            testDescription: "the score", policy: Case.policy(scopes: [floor]),
            answer: Case.Answer(verdict: .pass, reason: .scored), isWord: false
        ),
        One(
            testDescription: "no scope", policy: Case.policy(), actor: SignalCase.app,
            answer: Case.Answer(verdict: .pass, reason: .noScope), isWord: false
        ),
        One(
            testDescription: "a floor above the score", policy: Case.policy(scopes: [floor], rules: [noted]),
            destination: KeptStopClaimTests.claiming(),
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: false
        ),
        One(
            testDescription: "a grant", policy: Case.policy(scopes: [floor], grants: [Case.grant("kept.example")]),
            answer: Case.Answer(verdict: .pass, reason: .grant), isWord: false
        ),
        One(
            testDescription: "a grant that answers a sure Hold rule, with a floor above both",
            policy: Case.policy(
                scopes: [floor],
                rules: [noted, Case.rule(.anywhere, .hold, id: 2)],
                grants: [try! Grant(
                    id: TableFixture.grantID(1), subject: Fixture.grantSession,
                    destination: .address(Fixture.documentationAddress), kind: .untilTime, issued: TableFixture.issued,
                    expires: TableFixture.issued.adding(microseconds: 3_600_000_000)
                )]
            ),
            destination: KeptStopClaimTests.claiming(),
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: false
        ),
        One(
            testDescription: "a rule, above which a grant answers a Hold rule that only may fit",
            policy: Case.policy(
                rules: [Case.rule(Case.host("noted.example"), .hold), Case.rule(.anywhere, .note, id: 2)],
                grants: [KeptStopGrantTests.grant(KeptStopGrantTests.address, for: Fixture.grantSession)]
            ),
            destination: KeptStopClaimTests.claiming(),
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: false
        ),
        One(
            testDescription: "an entry of macOS's, for a flow that is macOS's on weak ground",
            policy: Case.policy(scopes: [system]), actor: .system(strength: .incomplete),
            answer: Case.Answer(verdict: .pass, reason: .inScope), isWord: false
        ),
        One(
            testDescription: "an entry, for a flow an outer session's scope notes",
            policy: Case.policy(scopes: [
                Case.scope(1, mayReach: [host]), Case.scope(2, owner: Fixture.otherAgentActor, onNew: .scored),
            ], rules: [Case.rule(.anywhere, .note, for: .actor(Fixture.otherAgentActor))]),
            actor: insideOther, answer: Case.Answer(verdict: .note, reason: .outerSession), isWord: false
        ),
        One(
            testDescription: "an entry, for a flow that one rule may fit and the session around it surely",
            policy: Case.policy(scopes: [KeptStopOuterTests.reaching], rules: [KeptStopOuterTests.elsewhere]),
            actor: .session(Case.session(inside: [KeptStopOuterTests.around], project: nil)),
            sessions: [Case.session(KeptStopOuterTests.around, project: TableFixture.otherProject)],
            answer: Case.Answer(verdict: .note, reason: .rule), isWord: false
        ),
        One(
            testDescription: "a rule that notes, and another that notes the session around it",
            policy: Case.policy(rules: [
                noteAll, Case.rule(.anywhere, .note, id: 2, for: .actor(Fixture.otherAgentActor)),
            ]),
            actor: insideOther, answer: Case.Answer(verdict: .note, reason: .outerSession), isWord: false
        ),
        One(
            testDescription: "a rule that stops", policy: Case.policy(rules: [Case.rule(host, .stop)]),
            answer: Case.Answer(verdict: .stop, reason: .rule), isWord: false
        ),
        One(
            testDescription: "a rule that holds", policy: Case.policy(rules: [Case.rule(host, .hold)]),
            answer: Case.Answer(verdict: .hold, reason: .rule), isWord: false
        ),
        One(
            testDescription: "a rule that stops, in Watch",
            policy: Case.policy(.watch, rules: [Case.rule(host, .stop)]),
            answer: Case.Answer(verdict: .stop, reason: .rule), isWord: false
        ),
    ]

    @Test(arguments: word + noWord)
    func `a flow goes through whatever was kept stopped only by the person's own sure word`(_ one: One) {
        let decision = one.decision
        #expect(decision.answer == one.answer)
        #expect(decision.outweighsKeepStopped == one.isWord, "\(decision.summary)")
    }
}
