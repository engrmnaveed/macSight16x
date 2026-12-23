// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// One rule that holds a session and one around it is one limit, however it reaches each of them, so the outer session
/// is not named for it (policy-engine §2).
extension DecisionOuterTests {
    /// Another session of the fixture's agent.
    static let same = TableFixture.root(pid: 53)

    /// The rule covers the session whose project is known, and may cover the other, which it then only tightens.
    @Test func `a rule that is certain for one session and doubtful for the one around it is one limit`() throws {
        let first = Fixture.named("new.example")
        let subject = try RuleSubject.agentInProject(agent: Fixture.agent, project: Fixture.project)
        let policy = Case.policy(
            // Nothing else holds the flow: the agent may reach the host wherever it works.
            scopes: [Case.scope(1, mayReach: [Case.host("new.example")])],
            rules: [Case.rule(.anywhere, .hold, for: subject)]
        )
        func decide(own: ProjectID?, around: ProjectID?) -> Decision {
            let session = Case.session(inside: [Self.same], project: own)
            // The table does not know the project of a session it has no record of.
            let known = [(session, own), (Case.session(Self.same, project: around), around)]
            return Case.decide(
                first,
                from: .session(session),
                under: policy,
                sessions: known.filter { $0.1 != nil }.map(\.0)
            )
        }
        for (own, around) in [(Fixture.project, nil), (nil, Fixture.project)] as [(ProjectID?, ProjectID?)] {
            let decision = decide(own: own, around: around)
            #expect(decision.answer == Answer(verdict: .hold, reason: .rule) && decision.outer == nil)
            #expect(decision.rule == TableFixture.ruleID(1) && decision.isConfirmed == (own != nil))
        }
        // In another project the rule covers neither, and the flow passes.
        #expect(decide(own: TableFixture.otherProject, around: TableFixture.otherProject).verdict == .pass)
    }

    /// The rule holds the flow only as a floor, below which nothing the scopes say can go: the same limit under each.
    /// A second limit in any one of the scopes is a reason to name the outer session, whatever the others repeat.
    @Test func `a rule that holds the flow under each scope the outer session may be under is one limit`() {
        // Only the program itself says that this is where it goes, so the rule tightens and does not decide.
        let claimed = Fixture.destination(
            [Fixture.name("claimed.example", .tlsClientHello)],
            address: SignalCase.elsewhere
        )
        let session = Case.session(inside: [Self.same], project: nil)
        func decide(askingIn asking: ProjectID?) -> Decision {
            // The table keeps them in the order of their projects, the one without first.
            let scopes = [nil, Fixture.project, TableFixture.otherProject].enumerated().map { index, project in
                Case.scope(
                    index + 1,
                    project: project,
                    alwaysAsk: project != nil && project == asking ? [.anywhere] : [],
                    mayReach: [.anywhere],
                    onNew: .note
                )
            }
            let rule = Case.rule(Case.host("claimed.example"), .hold, for: .actor(Fixture.agentActor))
            return Case.decide(
                claimed,
                from: .session(session),
                under: Case.policy(scopes: scopes, rules: [rule]),
                sessions: [session]
            )
        }
        let alone = decide(askingIn: nil)
        #expect(alone.answer == Answer(verdict: .hold, reason: .rule) && alone.outer == nil)
        #expect(!alone.isConfirmed)
        for project in [Fixture.project, TableFixture.otherProject] {
            let decision = decide(askingIn: project)
            #expect(decision.answer == Answer(verdict: .hold, reason: .outerSession))
            #expect(decision.outer == Decision.Outer(root: Self.same, reason: .rule))
        }
    }
}
