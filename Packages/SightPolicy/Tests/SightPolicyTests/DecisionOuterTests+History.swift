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

    /// The signals of a flow of the fixture's session as an outer session's agent has them, and those that agent's own
    /// flow has.
    private static func signals(
        asOf outer: SessionRoot,
        _ facts: SignalFacts,
        sessions: [FlowSession],
        history: DestinationHistory
    ) -> (inside: FlowSignals, own: FlowSignals) {
        let site = Fixture.named("some.example")
        let evaluator = Case.evaluator(Case.policy(), sessions: sessions, history: history)
        let flow = SignalCase.flow(site, from: .session(Case.session(inside: [outer])))
        let places = DestinationPlaces(site, in: evaluator.table.pool)
        let reading = DestinationReading(site, places, table: evaluator.table, index: evaluator.index)
        let inner = evaluator.signals(for: flow, facts: facts, reading)
        let alone = SignalCase.flow(site, from: .session(Case.session(outer)))
        return (
            evaluator.signals(inner, asOf: try? .agent(key: outer.agent), reading),
            evaluator.signals(for: alone, facts: facts, reading)
        )
    }

    /// The fault: the outer agent's upload is compared with what the inner agent usually sends.
    @Test func `an upload is held to what the outer agent usually sends, not to what the inner one does`() {
        let facts = SignalFacts(
            sentBytes: .known(100_000),
            localDevicesInLastMinute: .known(0),
            screenIsLocked: .known(false),
            idleTime: .known(.zero)
        )
        let history = DestinationHistory(
            byActor: [Fixture.agentActor: [], Case.unlistedActor: []],
            onThisMac: [],
            usualUpload: [Fixture.agentActor: 1_000_000, Case.unlistedActor: 1000]
        )
        let sessions = [Case.session(inside: [Self.unlisted]), Case.session(Self.unlisted)]
        let outer = Self.signals(asOf: Self.unlisted, facts, sessions: sessions, history: history)
        #expect(outer.inside == outer.own && outer.own.upload?.isOverKnownUsual == true)
    }

    /// The fault: an agent the table has no record of counts as one nothing can be said of.
    @Test func `an outer agent the table does not name has reached nothing`() {
        #expect(Case.evaluator(Case.policy(), sessions: []).table.place(of: Case.unlistedActor) == nil)
        let outer = Self.signals(asOf: Self.unlisted, SignalCase.quiet, sessions: [], history: .none)
        #expect(outer.inside.newForActor == .new && outer.inside == outer.own)
    }
}
