// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a scope gives a flow in Guard: every preset, every setting for something new against every score, and which
/// scope an actor is held to (policy-engine §2 steps 5 to 7, §3).
@Suite("Decisions: scopes and the score")
struct DecisionScopeTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    // MARK: Presets

    /// A destination and what each preset gives it, written out by hand.
    struct Row {
        let what: String
        let destination: FlowDestination
        let answers: [PresetKey: Answer]
    }

    static func outbound(_ address: String) -> FlowDestination {
        Fixture.at(Address.any(address))
    }

    /// Outside the scope of each preset but Trusted, whose setting notes it.
    static func outside(scored: Verdict) -> [PresetKey: Answer] {
        [
            .codingAgent: Answer(verdict: scored, reason: .scored),
            .modelOnly: Answer(verdict: .stop, reason: .onNewFloor),
            .trusted: Answer(verdict: .note, reason: .inScopeNew),
            .assistantBot: Answer(verdict: .hold, reason: scored == .hold ? .scored : .onNewFloor),
            .custom: Answer(verdict: scored, reason: .scored),
        ]
    }

    static func rows() -> [Row] {
        let reached = Answer(verdict: .pass, reason: .inScope)
        func reach(_ presets: [PresetKey], scored: Verdict) -> [PresetKey: Answer] {
            outside(scored: scored).merging(presets.map { ($0, reached) }) { $1 }
        }
        return [
            // The agent's own provider: 2 + 2 + 1 - 2 is 3, a Note where it is outside.
            Row(
                what: "its model provider",
                destination: Fixture.named("api.model.example"),
                answers: reach([.codingAgent, .modelOnly, .assistantBot], scored: .note)
            ),
            Row(
                what: "code hosting",
                destination: Fixture.named("git.code.example"),
                answers: reach([.codingAgent], scored: .note)
            ),
            // Recognized, and nothing lowers it: 2 + 2 + 1 is 5.
            Row(
                what: "documentation",
                destination: Fixture.named("docs.example"),
                answers: reach([.codingAgent], scored: .note)
            ),
            // 2 + 2 + 1 + 3 is 8.
            Row(
                what: "a site that moves data out",
                destination: Fixture.named("paste.example"),
                answers: outside(scored: .hold)
            ),
            // 2 + 2 + 1 + 1 is 6.
            Row(
                what: "a new name nothing recognizes",
                destination: Fixture.named("new.example"),
                answers: outside(scored: .hold)
            ),
        ]
    }

    static func preset(_ key: PresetKey) -> Policy {
        Case.policy(scopes: [
            Preset.named(key).scope(id: TableFixture.scopeID(1), owner: Fixture.agentActor, project: nil),
        ])
    }

    @Test(arguments: PresetKey.allCases)
    func `each preset gives an agent's first contacts what policy-engine §3 says`(_ key: PresetKey) {
        for row in Self.rows() {
            let decision = Case.decide(row.destination, under: Self.preset(key))
            #expect(decision.answer == row.answers[key], "\(row.what)")
        }
    }

    @Test func `this Mac is in scope for the presets that say so, by its direction`() {
        let reached = Answer(verdict: .pass, reason: .inScope)
        for key in [PresetKey.codingAgent, .modelOnly] {
            #expect(Case.decide(Self.outbound("127.0.0.1"), under: Self.preset(key)).answer == reached)
            #expect(Case.decide(Self.outbound("0.0.0.0"), under: Self.preset(key)).answer == reached)
        }
        let inbound = Fixture.destination(address: Address.any("::1"), port: 50000, direction: .known(.inbound))
        #expect(Case.decide(inbound, under: Self.preset(.assistantBot)).answer == reached)
        #expect(Case.decide(inbound, under: Self.preset(.modelOnly)).reason == .onNewFloor)
        #expect(Case.decide(Self.outbound("127.0.0.1"), under: Self.preset(.assistantBot)).reason == .onNewFloor)
        // Trusted takes this Mac as known, so nothing is noted.
        #expect(Case.decide(Self.outbound("127.0.0.1"), under: Self.preset(.trusted)).answer == reached)
    }

    @Test func `an agent with no scope of its own is on its registry preset, which is said to be nobody's`() {
        let registry = Case.decide(Fixture.named("docs.example"), under: Case.policy())
        #expect(registry.answer == Answer(verdict: .pass, reason: .inScope) && registry.scope == nil)
        let other = FlowActor.session(Case.session(TableFixture.root(pid: 9, agent: Fixture.otherAgent)))
        let stopped = Case.decide(Fixture.named("docs.example"), from: other, under: Case.policy())
        #expect(stopped.answer == Answer(verdict: .stop, reason: .onNewFloor))
        #expect(stopped.scope == nil && stopped.onNew == .stop)
    }

    // MARK: The score and the setting

    @Test func `the score maps to Pass, Note and Hold at its thresholds, for an agent with no scope`() {
        let flow = SignalCase.flow(
            Fixture.named("new.example"),
            from: .session(Case.session(TableFixture.root(pid: 3, agent: Case.unlisted)))
        )
        let verdicts: [Verdict] = [.pass, .pass, .pass, .note, .note, .note, .hold]
        let evaluator = Case.evaluator(Case.policy())
        for (score, verdict) in verdicts.enumerated() {
            let signals = Case.signals(score: score)
            #expect(signals.score == score)
            let decision = evaluator.decide(flow, signals, at: EvaluationMoment(time: Case.now))
            #expect(decision.answer == Answer(verdict: verdict, reason: .scored), "\(score)")
            #expect(decision.scope == nil && decision.onNew == nil)
        }
    }

    /// What each setting gives at a score of 2, 5 and 6: a Pass, a Note and a Hold by the score alone.
    struct Setting {
        let onNew: OnNew
        let newForActor: Newness
        let outside: [Answer]
        let anywhere: [Answer]
    }

    static func each(_ verdicts: [Verdict], _ reasons: [ReasonCode]) -> [Answer] {
        zip(verdicts, reasons).map { Answer(verdict: $0, reason: $1) }
    }

    static let inScope = Array(repeating: Answer(verdict: .pass, reason: .inScope), count: 3)

    static func new(_ verdicts: [Verdict]) -> [Answer] {
        verdicts.map { Answer(verdict: $0, reason: .inScopeNew) }
    }

    static let settings: [Setting] = [
        Setting(
            onNew: .scored, newForActor: .notNew,
            outside: each([.note, .note, .hold], [.onNewFloor, .scored, .scored]), anywhere: inScope
        ),
        Setting(
            onNew: .scored, newForActor: .notKnown,
            outside: each([.note, .note, .hold], [.onNewFloor, .scored, .scored]),
            anywhere: new([.note, .note, .hold])
        ),
        Setting(
            onNew: .note, newForActor: .notNew,
            outside: each([.pass, .note, .hold], [.scored, .scored, .scored]), anywhere: inScope
        ),
        Setting(
            onNew: .note, newForActor: .notKnown,
            outside: each([.note, .note, .hold], [.onNewFloor, .scored, .scored]),
            anywhere: new([.note, .note, .note])
        ),
        Setting(
            onNew: .hold, newForActor: .notNew,
            outside: each([.hold, .hold, .hold], [.onNewFloor, .onNewFloor, .scored]), anywhere: inScope
        ),
        Setting(
            onNew: .hold, newForActor: .notKnown,
            outside: each([.hold, .hold, .hold], [.onNewFloor, .onNewFloor, .scored]),
            anywhere: new([.hold, .hold, .hold])
        ),
        Setting(
            onNew: .stop, newForActor: .notNew,
            outside: each([.stop, .stop, .stop], [.onNewFloor, .onNewFloor, .onNewFloor]), anywhere: inScope
        ),
        Setting(
            onNew: .stop, newForActor: .notKnown,
            outside: each([.stop, .stop, .stop], [.onNewFloor, .onNewFloor, .onNewFloor]),
            anywhere: new([.stop, .stop, .stop])
        ),
    ]

    @Test(arguments: settings)
    func `each setting for something new raises the score's verdict and never lowers it`(_ setting: Setting) {
        let flow = SignalCase.flow(Fixture.named("new.example"), from: .session(Case.session()))
        for (scope, answers) in [
            (Case.scope(onNew: setting.onNew), setting.outside),
            (Case.scope(mayReach: [.anywhere], onNew: setting.onNew), setting.anywhere),
        ] {
            let evaluator = Case.evaluator(Case.policy(scopes: [scope]))
            for (score, answer) in zip([2, 5, 6], answers) {
                let signals = Case.signals(score: score, newForActor: setting.newForActor)
                let decision = evaluator.decide(flow, signals, at: EvaluationMoment(time: Case.now))
                #expect(decision.answer == answer, "\(setting.onNew), \(setting.newForActor), \(score)")
                #expect(decision.scope == TableFixture.scopeID(1))
                #expect(decision.onNew == (answer.reason == .inScope ? nil : setting.onNew))
            }
        }
    }

    @Test func `a destination that a scope names is in scope however new it is, though the scope reaches anywhere`() {
        let scope = Case.scope(mayReach: [.anywhere, Case.host("new.example")], onNew: .stop)
        let policy = Case.policy(scopes: [scope])
        #expect(Case.decide(Fixture.named("new.example"), under: policy).answer
            == Answer(verdict: .pass, reason: .inScope))
        #expect(Case.decide(Fixture.named("other.example"), under: policy).answer
            == Answer(verdict: .stop, reason: .inScopeNew))
    }

    // MARK: Which scope

    @Test func `a session is held to its project's scope, else to its agent's default`() {
        let scopes = [
            Case.scope(1, never: [Case.host("one.example")]),
            Case.scope(2, project: Fixture.project, never: [Case.host("two.example")]),
            Case.scope(3, project: TableFixture.otherProject, never: [Case.host("three.example")]),
        ]
        let hosts = ["one.example", "two.example", "three.example"]
        // A session whose project is not known may be under any of them (`DecisionNotKnownTests`).
        let projects: [(ProjectID, Int)] = [
            (Fixture.project, 1), (TableFixture.otherProject, 2), (ProjectID(rawValue: Fixture.id(0xC3)), 0),
        ]
        for (project, expected) in projects {
            let session = Case.session(project: project)
            for (place, host) in hosts.enumerated() {
                let decision = Case.decide(
                    Fixture.named(host),
                    from: .session(session),
                    under: Case.policy(scopes: scopes),
                    sessions: [session]
                )
                #expect((decision.reason == .never) == (place == expected), "\(host) in \(expected)")
                #expect(decision.scope == TableFixture.scopeID(expected + 1))
            }
        }
    }

    @Test func `an app is held to the scope the person gave it, and macOS to its own`() {
        let scopes = [
            Case.scope(1, owner: TableFixture.appActor, never: [Case.host("some.example")], onNew: .note),
            Case.scope(2, owner: .system, never: [Case.host("some.example")], onNew: .hold),
        ]
        let policy = Case.policy(scopes: scopes)
        for actor in [SignalCase.app, .possibleAgent(signature: TableFixture.app), .system(strength: .observed)] {
            #expect(Case.decide(Fixture.named("some.example"), from: actor, under: policy).reason == .never)
        }
        #expect(Case.decide(Fixture.named("some.example"), from: .program, under: policy).reason == .noScope)
    }
}
