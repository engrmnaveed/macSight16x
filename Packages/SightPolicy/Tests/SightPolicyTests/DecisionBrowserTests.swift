// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a scope gives a browser's own flow (policy-engine §3). Nothing it reaches is remembered (decision #98), so no
/// destination is new for it: a setting for something new acts only outside the scope, and only where it does not turn
/// on newness.
@Suite("Decisions: a browser with a scope")
struct DecisionBrowserTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    static func decide(
        _ destination: FlowDestination,
        _ scope: Scope,
        isBrowser: Bool = true,
        from actor: FlowActor = SignalCase.app
    ) -> Decision {
        let evaluator = Case.evaluator(Case.policy(scopes: [scope]))
        let flow = SignalCase.flow(destination, from: actor, historyIsNotKept: isBrowser)
        return evaluator.decide(
            flow,
            evaluator.signals(for: flow, facts: SignalCase.quiet),
            at: EvaluationMoment(time: Case.now)
        )
    }

    static func scope(_ onNew: OnNew, mayReach: [ScopeEntry.Target] = []) -> Scope {
        Case.scope(owner: TableFixture.appActor, mayReach: mayReach, onNew: onNew)
    }

    static let everySetting: [OnNew] = [.scored, .note, .hold, .stop]

    @Test(arguments: everySetting)
    func `in a scope that reaches anywhere a browser's flow is in scope, whatever the setting`(_ onNew: OnNew) {
        let scope = Self.scope(onNew, mayReach: [.anywhere])
        for destination in [Fixture.named("new.example"), Fixture.destination(address: nil)] {
            let browser = Self.decide(destination, scope)
            #expect(browser.answer == Answer(verdict: .pass, reason: .inScope))
            #expect(browser.onNew == nil && browser.scope == TableFixture.scopeID(1))
            // Any other app gets the setting: its history is kept, and there is nothing in it.
            #expect(Self.decide(destination, scope, isBrowser: false).verdict != .pass)
        }
    }

    @Test func `outside its scope a browser's flow gets the setting, but for the one that acts on what is new`() {
        // An app's flow to a name nothing recognizes scores 1, and 3 more where its history is read.
        let browsers: [Answer] = [
            Answer(verdict: .note, reason: .onNewFloor), Answer(verdict: .pass, reason: .scored),
            Answer(verdict: .hold, reason: .onNewFloor), Answer(verdict: .stop, reason: .onNewFloor),
        ]
        let apps: [Answer] = [
            Answer(verdict: .note, reason: .scored), Answer(verdict: .note, reason: .scored),
            Answer(verdict: .hold, reason: .onNewFloor), Answer(verdict: .stop, reason: .onNewFloor),
        ]
        let destination = Fixture.named("new.example")
        for (place, onNew) in Self.everySetting.enumerated() {
            #expect(Self.decide(destination, Self.scope(onNew)).answer == browsers[place], "\(onNew)")
            #expect(Self.decide(destination, Self.scope(onNew), isBrowser: false).answer == apps[place], "\(onNew)")
        }
    }

    @Test func `a browser's flow with no address is held outside its scope, as any actor's`() {
        let nowhere = Fixture.destination(address: nil)
        #expect(Self.decide(nowhere, Self.scope(.note)).answer == Answer(verdict: .hold, reason: .destinationNotKnown))
    }

    @Test func `the mark lets nothing off for an agent's session or for macOS`() {
        let destination = Fixture.named("new.example")
        for (owner, actor) in [
            (Fixture.agentActor, FlowActor.session(Case.session())),
            (.system, .system(strength: .observed)),
        ] {
            let scope = Case.scope(owner: owner, mayReach: [.anywhere], onNew: .hold)
            for isMarked in [true, false] {
                let decision = Self.decide(destination, scope, isBrowser: isMarked, from: actor)
                #expect(decision.answer == Answer(verdict: .hold, reason: .inScopeNew), "\(actor)")
            }
        }
    }
}
