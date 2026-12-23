// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What is new is asked of each agent's own history, the outer session's as its own flow's would be.
extension DecisionOuterTests {
    @Test func `what is new is asked of the outer agent's own history`() {
        let scopes = [
            Case.scope(1, mayReach: [.anywhere], onNew: .note),
            Case.scope(2, owner: Fixture.otherAgentActor, mayReach: [.anywhere], onNew: .note),
        ]
        func decide(inner: Bool, outer: Bool) -> Decision {
            let reached: Set<KnownDestination> = [SignalCase.name("some.example")]
            return Self.decide(
                Fixture.named("some.example"),
                under: Case.policy(scopes: scopes),
                history: DestinationHistory(
                    byActor: [
                        Fixture.agentActor: inner ? reached : [], Fixture.otherAgentActor: outer ? reached : [],
                    ],
                    onThisMac: [],
                    usualUpload: [:]
                )
            )
        }
        #expect(decide(inner: true, outer: true).answer == Answer(verdict: .pass, reason: .inScope))
        #expect(decide(inner: false, outer: true).answer == Answer(verdict: .note, reason: .inScopeNew))
        let outer = decide(inner: true, outer: false)
        #expect(outer.answer == Answer(verdict: .note, reason: .outerSession))
        #expect(outer.outer?.reason == .inScopeNew && outer.scope == TableFixture.scopeID(2))
    }

    /// The Mac's own record can lack what an agent has reached, where it was left out to fit. Then the outer session is
    /// scored as its own flow would be, not let off for what the agent inside it did.
    @Test func `what the inner agent reached does not stand for the Mac's own record`() {
        let site = Fixture.named("some.example")
        let history = DestinationHistory(
            byActor: [Fixture.agentActor: [SignalCase.name("some.example")]],
            onThisMac: [],
            usualUpload: [:]
        )
        let unlisted = FlowActor.session(Case.session(Self.unlisted))
        let alone = Case.decide(site, from: unlisted, under: Case.policy(), history: history)
        #expect(alone.answer == Answer(verdict: .hold, reason: .scored))
        let inside = Self.decide(site, inside: [Self.unlisted], history: history)
        #expect(inside.answer == Answer(verdict: .hold, reason: .outerSession) && inside.outer?.reason == .scored)
    }
}
