// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Each step of policy-engine §2 on its own, in each mode.
@Suite("Decisions: the steps, in order")
struct DecisionStepTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    static let bot = FlowActor.session(Case.session(
        TableFixture.root(pid: 9, agent: AgentKey(rawValue: "example-bot")),
        kind: .bot
    ))

    /// What one policy, but for its mode, gives one flow in each mode.
    struct Row {
        let what: Comment
        var actor = FlowActor.session(Case.session())
        let destination: FlowDestination
        let policy: Policy
        let watch: Answer
        let `guard`: Answer
        let lockdown: Answer
    }

    static func check(_ row: Row) {
        for (mode, expected) in [(Mode.watch, row.watch), (.guard, row.guard), (.lockdown, row.lockdown)] {
            var policy = row.policy
            policy.mode = mode
            let decision = Case.decide(row.destination, from: row.actor, under: policy)
            #expect(decision.answer == expected, "\(mode): \(row.what)")
            // Watch says what Guard would have done, and no other mode does.
            #expect(decision.inGuard == (mode == .watch ? row.guard : nil), "\(mode): \(row.what)")
        }
    }

    static func row(
        _ what: Comment,
        from actor: FlowActor = .session(Case.session()),
        to name: String = "new.example",
        _ policy: Policy,
        _ answers: [Answer]
    ) -> Row {
        Row(
            what: what,
            actor: actor,
            destination: Fixture.named(name),
            policy: policy,
            watch: answers[0],
            guard: answers[1],
            lockdown: answers[2]
        )
    }

    static func all(_ verdict: Verdict, _ reason: ReasonCode) -> [Answer] {
        Array(repeating: Answer(verdict: verdict, reason: reason), count: 3)
    }

    static let watched = Answer(verdict: .pass, reason: .watch)

    // MARK: 1. The pause

    @Test func `a paused actor is stopped in every mode, before any rule, grant or scope`() {
        let passes = [Case.rule(.anywhere, .pass)]
        let grants = [Case.grant("new.example")]
        let agent = Case.policy(rules: passes, grants: grants, paused: [Fixture.agentActor])
        Self.check(Self.row("an agent", agent, Self.all(.stop, .pausedActor)))
        let app = Case.policy(rules: passes, paused: [TableFixture.appActor])
        Self.check(Self.row("an app", from: SignalCase.app, app, Self.all(.stop, .pausedActor)))
        let maybe = FlowActor.possibleAgent(signature: TableFixture.app)
        Self.check(Self.row("a program that may be an agent", from: maybe, app, Self.all(.stop, .pausedActor)))
    }

    @Test func `all agents paused stops agents and bots in every mode, and nobody else`() {
        let paused = Case.policy(rules: [Case.rule(.anywhere, .pass)], allAgentsPaused: true)
        Self.check(Self.row("an agent", paused, Self.all(.stop, .pausedAllAgents)))
        Self.check(Self.row("a bot", from: Self.bot, paused, Self.all(.stop, .pausedAllAgents)))
        let others: [FlowActor] = [
            SignalCase.app, .possibleAgent(signature: TableFixture.app), .system(strength: .observed), .program,
            .notKnown,
        ]
        for actor in others {
            var policy = paused
            for mode in Mode.allCases {
                policy.mode = mode
                let decision = Case.decide(Fixture.named("new.example"), from: actor, under: policy)
                #expect(decision.verdict == .pass, "\(mode): \(actor)")
            }
        }
    }

    @Test func `an actor paused by name is said to be, though all agents are paused too`() {
        let policy = Case.policy(paused: [Fixture.agentActor], allAgentsPaused: true)
        #expect(Case.decide(Fixture.named("new.example"), under: policy).reason == .pausedActor)
    }

    // MARK: 2. The rules

    @Test func `a rule gives its verdict, and in Watch only a Stop rule does`() {
        for verdict in Verdict.allCases {
            let policy = Case.policy(rules: [Case.rule(.anywhere, verdict)])
            let given = Answer(verdict: verdict, reason: .rule)
            let watch = verdict == .stop ? given : Self.watched
            for actor in [FlowActor.session(Case.session()), SignalCase.app, .notKnown] {
                Self.check(Self.row("\(verdict)", from: actor, policy, [watch, given, given]))
            }
        }
        let decision = Case.decide(
            Fixture.named("new.example"),
            under: Case.policy(rules: [Case.rule(.anywhere, .hold, id: 7)])
        )
        #expect(decision.rule == TableFixture.ruleID(7) && decision.isConfirmed)
        #expect(decision.scope == nil && decision.grant == nil && decision.onNew == nil && decision.outer == nil)
    }

    // MARK: 3. The grants

    @Test func `a live grant passes, before the scope's lists and Lockdown`() {
        let grant = Case.grant("paste.example", id: 5)
        let policy = Case.policy(
            scopes: [Case.scope(project: Fixture.project, never: [Case.host("paste.example")], onNew: .stop)],
            grants: [grant]
        )
        let given = Answer(verdict: .pass, reason: .grant)
        Self.check(Self.row("a grant", to: "paste.example", policy, [Self.watched, given, given]))
        let decision = Case.decide(Fixture.named("paste.example"), under: policy)
        #expect(decision.grant == TableFixture.grantID(5) && decision.rule == nil && decision.scope == nil)
    }

    // MARK: 5. The scope's lists

    @Test func `the lists are read strictest first`() {
        let host = Case.host("some.example")
        let never = Case.scope(never: [host], alwaysAsk: [host], mayReach: [host])
        let ask = Case.scope(alwaysAsk: [host], mayReach: [host])
        let reach = Case.scope(mayReach: [host])
        let rows: [(Scope, Answer)] = [
            (never, Answer(verdict: .stop, reason: .never)),
            (ask, Answer(verdict: .hold, reason: .alwaysAsk)),
            (reach, Answer(verdict: .pass, reason: .inScope)),
        ]
        for (scope, answer) in rows {
            let policy = Case.policy(scopes: [scope])
            Self.check(Self.row("\(answer.reason)", to: "some.example", policy, [Self.watched, answer, answer]))
            #expect(Case.decide(Fixture.named("some.example"), under: policy).scope == TableFixture.scopeID(1))
        }
    }

    // MARK: 6. Outside the scope, or with none

    @Test func `outside its scope an agent is scored in Guard and stopped in Lockdown`() {
        let hold = Answer(verdict: .hold, reason: .scored)
        let lockdown = Answer(verdict: .stop, reason: .lockdown)
        let scoped = Case.policy(scopes: [Case.scope()])
        Self.check(Self.row("with a scope", scoped, [Self.watched, hold, lockdown]))
        let unlisted = FlowActor.session(Case.session(TableFixture.root(pid: 3, agent: Case.unlisted)))
        Self.check(Self.row("with none", from: unlisted, Case.policy(), [Self.watched, hold, lockdown]))
        // An app the person gave a scope is held to it as an agent is.
        let app = Case.policy(scopes: [Case.scope(owner: TableFixture.appActor)])
        let note = Answer(verdict: .note, reason: .scored)
        Self.check(Self.row("an app with a scope", from: SignalCase.app, app, [Self.watched, note, lockdown]))
    }

    // MARK: 7. Apps and macOS

    @Test func `an app, macOS and a program nothing names pass with no scope, in Lockdown too`() {
        let passes = Answer(verdict: .pass, reason: .noScope)
        let actors: [FlowActor] = [
            SignalCase.app, .app(signature: nil), .possibleAgent(signature: nil), .system(strength: .observed),
            .system(strength: .incomplete), .program, .notKnown,
        ]
        for actor in actors {
            Self.check(Self.row("\(actor)", from: actor, Case.policy(), [Self.watched, passes, passes]))
        }
        // It needs no address for that either.
        let nowhere = Fixture.destination(address: nil, direction: .unknown(.notReported))
        #expect(Case.decide(nowhere, from: SignalCase.app, under: Case.policy()).answer == passes)
    }

    // MARK: Another account's

    @Test func `another account's flow passes before every step, in every mode`() {
        let shown = Answer(verdict: .pass, reason: .otherAccount)
        for mode in Mode.allCases {
            let policy = Case.policy(
                mode,
                scopes: [Case.scope(never: [.anywhere])],
                rules: [Case.rule(.anywhere, .stop)],
                paused: [Fixture.agentActor],
                allAgentsPaused: true
            )
            var flow = SignalCase.flow(Fixture.named("new.example"), from: .session(Case.session()))
            flow.isOtherAccount = true
            let evaluator = Case.evaluator(policy)
            let signals = evaluator.signals(for: flow, facts: SignalCase.quiet)
            let decision = evaluator.decide(flow, signals, at: EvaluationMoment(time: Case.now))
            #expect(decision.answer == shown && decision.outer == nil, "\(mode)")
            #expect(decision.inGuard == (mode == .watch ? shown : nil), "\(mode)")
        }
    }

    @Test func `a decision codes and decodes as itself`() throws {
        let decisions = [
            Case.decide(Fixture.named("new.example"), under: Case.policy(.watch)),
            Case.decide(Fixture.named("new.example"), under: Case.policy(rules: [Case.rule(.anywhere, .note)])),
        ]
        #expect(try Coding.throughJSON(decisions) == decisions)
        #expect(try Coding.throughPropertyList(decisions) == decisions)
    }
}
