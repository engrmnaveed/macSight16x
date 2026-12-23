// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A Stop rule that names an outer session's agent holds against a rule that names the inner session, whatever comes
/// before it that does not decide. Each test names the fault it was written for.
extension DecisionOuterTests {
    /// The fault: a rule that passes for the outer agent in one project counts where the outer session's project is not
    /// known.
    @Test func `an outer Stop holds though a rule for a project the outer session may be in passes`() throws {
        let docs = Case.host("docs.example")
        let inProject = try RuleSubject.agentInProject(agent: Fixture.otherAgent, project: Fixture.project)
        let rules = [
            Case.rule(docs, .pass, id: 1, for: Fixture.sessionSubject),
            Case.rule(docs, .pass, id: 2, for: inProject),
            Case.rule(.anywhere, .stop, id: 3, for: .actor(Fixture.otherAgentActor)),
        ]
        let session = Case.session(inside: [Self.strict])
        // The table does not know the outer session, and so not its project.
        let decision = Case.decide(
            Self.docs, from: .session(session), under: Case.policy(rules: rules), sessions: [session]
        )
        #expect(decision.answer == Answer(verdict: .stop, reason: .outerSession))
        #expect(decision.rule == TableFixture.ruleID(3))
    }

    /// The fault: a Note rule met by a claimed name, which is only a floor, ends the search for the Stop.
    @Test func `an outer Stop holds though a claimed name meets a Note before it`() {
        let rules = [
            Case.rule(.address(SignalCase.elsewhere), .pass, id: 1, for: Fixture.sessionSubject),
            Case.rule(Case.host("claimed.example"), .note, id: 2, for: .actor(Fixture.otherAgentActor)),
            Case.rule(.anywhere, .stop, id: 3, for: .actor(Fixture.otherAgentActor)),
        ]
        let claimed = Fixture.name("claimed.example", .tlsClientHello)
        let site = Fixture.destination([claimed], address: SignalCase.elsewhere)
        let decision = Self.decide(site, under: Case.policy(rules: rules))
        #expect(decision.answer == Answer(verdict: .stop, reason: .outerSession))
        #expect(decision.rule == TableFixture.ruleID(3))
    }
}
