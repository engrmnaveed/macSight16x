// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A hold the person asked for, by Always ask or by a rule that holds, on a match that is only a floor, where a later
/// step holds the flow as well. It is theirs all the same: where nobody was asked it ends by Stop, never by the default
/// (policy-engine §2, §6).
@Suite("Holds asked for that a later step gives as well")
struct HoldFloorTieTests {
    /// Why the match is only a floor.
    enum Form: CaseIterable {
        /// An entry on a category, and a name that is another service's beneath its domain (policy-engine §8.2).
        case beneathAnother
        /// An entry on a host, and a name that only the program gave.
        case claimedName
        /// An entry on a block, and an address that is not known.
        case addressNotKnown

        var target: ScopeEntry.Target {
            switch self {
            case .beneathAnother: .category(.modelProviders)
            case .claimedName: DecisionCase.host("code.example")
            case .addressNotKnown: .range(Address.range("203.0.113.0/24"))
            }
        }

        var destination: FlowDestination {
            switch self {
            case .beneathAnother: Fixture.named("x.models.cloud.example")
            case .claimedName: Fixture.destination(
                    [Fixture.name("code.example", .tlsClientHello)],
                    address: Address.v4("203.0.113.7")
                )
            case .addressNotKnown: Fixture.destination([Fixture.name("new.example")], address: nil)
            }
        }
    }

    /// Who the flow is from.
    enum Who: CaseIterable {
        case app, agent

        var actor: FlowActor {
            switch self {
            case .app: Holder.signedApp
            case .agent: .session(DecisionCase.session())
            }
        }
    }

    /// How the person asked to be asked.
    enum Asked: CaseIterable {
        case alwaysAsk, holdRule
    }

    /// What else holds the flow.
    enum Later: CaseIterable {
        case score, setting
    }

    static let compiler = PolicyCompiler(
        registry: TableFixture.registry,
        classes: try! DestinationClasses(identity: TableFixture.identity, services: [
            TableFixture.service("example-cloud", "model-providers", domains: ["cloud.example"]),
            TableFixture.service("example-models", "analytics", domains: ["models.cloud.example"]),
        ]),
        suffixes: TableFixture.suffixes
    )

    /// Nobody's answer lets a flow through, an agent's too, so that only what the person asked for stops one.
    static let settings = try! PolicySettings(
        noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 30, holdCapSeconds: 60, agentTimeout: .pass, appTimeout: .pass
    )

    static func decide(
        _ who: Who,
        _ destination: FlowDestination,
        under policy: Policy,
        _ later: Later,
        sessions: [FlowSession] = [DecisionCase.session()]
    ) -> Decision {
        let evaluator = try! PolicyEvaluator(compiler.compile(policy, sessions: sessions))
        return evaluator.decide(
            SignalCase.flow(destination, from: who.actor),
            DecisionCase.signals(score: later == .score ? 6 : 3),
            at: EvaluationMoment(time: DecisionCase.now)
        )
    }

    /// How a held flow ends that never reached the prompt: two holds before it take up its 60 seconds.
    static func unaskedEnd(of decision: Decision, _ actor: FlowActor, _ destination: FlowDestination) throws
        -> HoldEnding
    {
        var bench = HoldBench(settings: settings)
        bench.hold(bench.flow(to: Fixture.named("a.example")))
        bench.hold(bench.flow(to: Fixture.named("b.example")))
        let last = try bench.wait(
            bench.flow(actor, to: destination, reason: decision.reason, rule: decision.rule)
        )
        bench.clock.advance(seconds: 60)
        return try #require(bench.look().first { $0.hold == last }).ending
    }

    @Test(arguments: Form.allCases, Who.allCases)
    func `a hold the person asked for ends by Stop where nobody was asked, whatever else holds the flow`(
        form: Form, who: Who
    ) throws {
        let owner = try #require(who.actor.policyOwner)
        for asked in Asked.allCases {
            for later in Later.allCases {
                let policy = DecisionCase.policy(
                    scopes: [DecisionCase.scope(
                        owner: owner,
                        alwaysAsk: asked == .alwaysAsk ? [form.target] : [],
                        onNew: later == .setting ? .hold : .scored
                    )],
                    rules: asked == .holdRule ? [DecisionCase.rule(form.target, .hold)] : []
                )
                let decision = Self.decide(who, form.destination, under: policy, later)
                let said = "\(form), \(who), \(asked), \(later): \(decision.summary)"
                #expect(decision.verdict == .hold, "\(said)")
                #expect(try Self.unaskedEnd(of: decision, who.actor, form.destination) == .timedOut(.stop), "\(said)")
                // May reach is read after what asks here, so an entry there would change nothing.
                var bench = HoldBench()
                let held = bench.flow(who.actor, to: form.destination, reason: decision.reason, rule: decision.rule)
                #expect(!HoldChoice.offered(for: held, waiting: 1).contains(.addToScope), "\(said)")
            }
        }
    }

    /// A session the table does not know is held to every scope of its agent. The default scope reaches the category,
    /// and so not what is another service's beneath it, which the score holds; the project's scope always asks there.
    @Test func `of several scopes that hold a flow the one that always asks is named`() throws {
        let destination = Form.beneathAnother.destination
        let always = DecisionCase.host("x.models.cloud.example")
        let reached = Form.beneathAnother.target
        // By the number of the scope that asks: the project's, then the default.
        let orders = [
            2: [
                DecisionCase.scope(1, mayReach: [reached]),
                DecisionCase.scope(2, project: Fixture.project, alwaysAsk: [always]),
            ],
            1: [
                DecisionCase.scope(1, alwaysAsk: [always]),
                DecisionCase.scope(2, project: Fixture.project, mayReach: [reached]),
            ],
        ]
        for (asking, scopes) in orders {
            let policy = DecisionCase.policy(scopes: scopes)
            let decision = Self.decide(.agent, destination, under: policy, .score, sessions: [])
            let said = "scope \(asking) asks: \(decision.summary)"
            #expect(decision.answer == Decision.InGuard(verdict: .hold, reason: .alwaysAsk), "\(said)")
            #expect(decision.scope == TableFixture.scopeID(asking), "\(said)")
            #expect(try Self.unaskedEnd(of: decision, Who.agent.actor, destination) == .timedOut(.stop), "\(said)")
        }
    }

    /// What nobody asked for still ends by the default: the score's own hold, with no floor or with a Note under it.
    @Test(arguments: Who.allCases)
    func `a hold only the score gives ends by the default`(_ who: Who) throws {
        let owner = try #require(who.actor.policyOwner)
        for form in Form.allCases {
            for rules in [[], [DecisionCase.rule(form.target, .note)]] {
                let policy = DecisionCase.policy(scopes: [DecisionCase.scope(owner: owner)], rules: rules)
                let decision = Self.decide(who, form.destination, under: policy, .score)
                let said = "\(form), \(rules.count) rules: \(decision.summary)"
                #expect(decision.verdict == .hold && !HoldKind(decision.reason).isAskedFor, "\(said)")
                #expect(try Self.unaskedEnd(of: decision, who.actor, form.destination) == .timedOut(.pass), "\(said)")
            }
        }
    }
}
