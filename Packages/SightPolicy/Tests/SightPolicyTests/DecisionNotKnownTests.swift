// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the evaluator gives where a fact is missing: never a looser verdict than with it, and never a wait
/// (policy-engine §2, §4).
@Suite("Decisions: facts that are not known")
struct DecisionNotKnownTests {
    typealias Case = DecisionCase
    typealias Answer = DecisionCase.Answer

    static let nowhere = Fixture.destination(address: nil)

    // MARK: The address

    @Test func `a flow whose address is not known is held where it would be scored, whatever its score`() {
        let hold = Answer(verdict: .hold, reason: .destinationNotKnown)
        let unlisted = FlowActor.session(Case.session(TableFixture.root(pid: 3, agent: Case.unlisted)))
        #expect(Case.decide(Self.nowhere, under: Case.policy()).answer == hold)
        #expect(Case.decide(Self.nowhere, from: unlisted, under: Case.policy()).answer == hold)
        // A name tied to the flow does not make up for it.
        let named = Fixture.destination([Fixture.name("new.example")], address: nil)
        #expect(Case.decide(named, under: Case.policy()).answer == hold)
        // With every signal silent, for an app too.
        let app = Case.policy(scopes: [Case.scope(owner: TableFixture.appActor)])
        #expect(Case.decide(Self.nowhere, from: SignalCase.app, under: app).answer == hold)
    }

    @Test func `with no address the setting for something new still raises, and Lockdown still stops`() {
        let settings: [(OnNew, Answer)] = [
            (.scored, Answer(verdict: .hold, reason: .destinationNotKnown)),
            (.note, Answer(verdict: .hold, reason: .destinationNotKnown)),
            (.hold, Answer(verdict: .hold, reason: .destinationNotKnown)),
            (.stop, Answer(verdict: .stop, reason: .onNewFloor)),
        ]
        for (onNew, answer) in settings {
            let policy = Case.policy(scopes: [Case.scope(onNew: onNew)])
            #expect(Case.decide(Self.nowhere, under: policy).answer == answer, "\(onNew)")
        }
        let lockdown = Case.decide(Self.nowhere, under: Case.policy(.lockdown))
        #expect(lockdown.answer == Answer(verdict: .stop, reason: .lockdown))
    }

    @Test func `in a scope that reaches anywhere its setting for something new decides, and the score cannot`() {
        let settings: [(OnNew, Verdict)] = [(.scored, .hold), (.note, .note), (.hold, .hold), (.stop, .stop)]
        for (onNew, verdict) in settings {
            let policy = Case.policy(scopes: [Case.scope(mayReach: [.anywhere], onNew: onNew)])
            let decision = Case.decide(Self.nowhere, under: policy)
            #expect(decision.answer == Answer(verdict: verdict, reason: .destinationNotKnown), "\(onNew)")
        }
    }

    @Test func `with no address a Never on a block stops, and an Always ask or a rule that holds is a floor`() {
        let block = ScopeEntry.Target.range(Address.range("203.0.113.0/24"))
        let never = Case.decide(Self.nowhere, under: Case.policy(scopes: [Case.scope(never: [block])]))
        #expect(never.answer == Answer(verdict: .stop, reason: .never) && !never.isConfirmed)
        // An app with no scope is not asked its score, so only the rule holds it.
        let rule = Case.policy(rules: [Case.rule(block, .hold)])
        let held = Case.decide(Self.nowhere, from: SignalCase.app, under: rule)
        #expect(held.answer == Answer(verdict: .hold, reason: .rule) && !held.isConfirmed)
        // By name the flow is in scope, and may still go where the person wants to be asked.
        let scope = Case.scope(alwaysAsk: [block], mayReach: [Case.host("some.example")])
        let named = Fixture.destination([Fixture.name("some.example")], address: nil)
        let asked = Case.decide(named, under: Case.policy(scopes: [scope]))
        #expect(asked.answer == Answer(verdict: .hold, reason: .alwaysAsk) && !asked.isConfirmed)
    }

    @Test func `a May reach entry needs a known direction`() {
        let policy = Case.policy(scopes: [Case.scope(mayReach: [Case.host("some.example")])])
        let names = [Fixture.name("some.example")]
        #expect(Case.decide(Fixture.destination(names), under: policy).reason == .inScope)
        let hidden = Fixture.destination(names, direction: .unknown(.notReported))
        #expect(Case.decide(hidden, under: policy).reason == .scored)
    }

    // MARK: The project and the sessions around

    static let scopes = [
        Case.scope(1, mayReach: [.anywhere], onNew: .note),
        Case.scope(2, project: Fixture.project, mayReach: [.anywhere], onNew: .note),
        Case.scope(3, project: TableFixture.otherProject, never: [Case.host("some.example")]),
    ]

    /// The decision on a flow to a host that only the scope of another project refuses.
    static func decide(_ session: FlowSession, recorded: [FlowSession], scopes: [Scope] = scopes) -> Decision {
        Case.decide(
            Fixture.named("some.example"),
            from: .session(session),
            under: Case.policy(scopes: scopes),
            sessions: recorded
        )
    }

    @Test func `where the project or the sessions around are not known the strictest of the agent's scopes holds`() {
        let known = Case.session()
        #expect(Self.decide(known, recorded: [known]).verdict == .note)
        // The key need not repeat what the table says.
        #expect(Self.decide(Case.session(project: nil), recorded: [known]).verdict == .note)
        let elsewhere = ProjectID(rawValue: Fixture.id(0xC3))
        // What is not known, with the flow's session and the table's record of it.
        struct Doubt {
            let what: Comment
            let session: FlowSession
            var recorded: FlowSession?
        }
        let doubtful = [
            Doubt(what: "the table does not know the session", session: known),
            Doubt(what: "they name different projects", session: Case.session(project: elsewhere), recorded: known),
            Doubt(what: "only the key names a project", session: known, recorded: Case.session(project: nil)),
            Doubt(what: "nothing names one", session: Case.session(project: nil), recorded: Case.session(project: nil)),
            Doubt(what: "the flow's chain is not complete", session: Case.session(isComplete: false), recorded: known),
            Doubt(what: "the flow's chain left sessions out", session: Case.session(leftOut: 1), recorded: known),
            Doubt(what: "the table's chain is not complete", session: known, recorded: Case.session(isComplete: false)),
        ]
        for doubt in doubtful {
            let decision = Self.decide(doubt.session, recorded: doubt.recorded.map { [$0] } ?? [])
            #expect(decision.answer == Answer(verdict: .stop, reason: .never), doubt.what)
            #expect(decision.scope == TableFixture.scopeID(3), doubt.what)
        }
    }

    /// A scope that gives a flow to `some.example` this verdict, by a list that names it or, for a Note, by its setting
    /// for something new.
    static func scope(_ verdict: Verdict, _ id: Int, project: ProjectID? = nil) -> Scope {
        let host = Case.host("some.example")
        return Case.scope(
            id,
            project: project,
            never: verdict == .stop ? [host] : [],
            alwaysAsk: verdict == .hold ? [host] : [],
            mayReach: verdict == .note ? [.anywhere] : [host],
            onNew: .note
        )
    }

    /// Two scopes that disagree: the default one and a project's, or those of two projects beside a default that lets
    /// everything here through.
    static func disagreeing(_ one: Verdict, _ other: Verdict) -> [[Scope]] {
        let second = scope(other, 2, project: Fixture.project)
        return [
            [scope(one, 1), second],
            [scope(.pass, 3), scope(one, 1, project: TableFixture.otherProject), second],
        ]
    }

    /// The table can only say that it does not know a session's project, never that the session works in none. The
    /// fault: a session it lists without one is held to the agent's default scope alone.
    @Test func `a session with no known project gets the stricter of two scopes, whether the table lists it or not`() {
        let session = Case.session(project: nil)
        let inner = Case.session(TableFixture.root(pid: 3, agent: Case.unlisted), inside: [session.root])
        let open = Case.scope(4, owner: Case.unlistedActor, mayReach: [Case.host("some.example")])
        for one in Verdict.allCases {
            for other in Verdict.allCases where other != one {
                let verdict = Verdict.stricter(one, other)
                let named = TableFixture.scopeID(verdict == one ? 1 : 2)
                for scopes in Self.disagreeing(one, other) {
                    for recorded in [[session], []] {
                        let what = "\(one), \(other) of \(scopes.count), listed: \(!recorded.isEmpty)"
                        let own = Self.decide(session, recorded: recorded, scopes: scopes)
                        #expect(own.verdict == verdict && own.scope == named, "\(what): \(own.summary)")
                        // The same around another agent's session, which its own scope lets through.
                        let around = Self.decide(inner, recorded: recorded + [inner], scopes: scopes + [open])
                        #expect(around.verdict == verdict && around.scope == named, "\(what): \(around.summary)")
                        #expect(around.outer?.root == session.root, "\(what): \(around.summary)")
                    }
                }
            }
        }
    }

    @Test func `an agent with no default scope may be under none, and is then scored`() {
        let unlisted = TableFixture.root(pid: 3, agent: Case.unlisted)
        let owner = Case.unlistedActor
        let open = Case.scope(1, owner: owner, project: Fixture.project, mayReach: [.anywhere], onNew: .note)
        let recorded = Case.session(unlisted)
        #expect(Self.decide(recorded, recorded: [recorded], scopes: [open]).verdict == .note)
        // It may be at work in a project with no scope, where the score holds it.
        let nowhere = Case.session(unlisted, project: nil)
        for (session, table) in [(recorded, []), (nowhere, []), (nowhere, [nowhere])] {
            let decision = Self.decide(session, recorded: table, scopes: [open])
            #expect(decision.answer == Answer(verdict: .hold, reason: .scored) && decision.scope == nil)
        }
    }

    @Test func `a rule for the agent in a project only tightens where the project is not known`() throws {
        let subject = try RuleSubject.agentInProject(agent: Fixture.agent, project: TableFixture.otherProject)
        let rows: [(Verdict, Answer)] = [
            (.pass, Answer(verdict: .pass, reason: .inScope)), (.note, Answer(verdict: .note, reason: .rule)),
            (.hold, Answer(verdict: .hold, reason: .rule)), (.stop, Answer(verdict: .stop, reason: .rule)),
        ]
        for (verdict, answer) in rows {
            let policy = Case.policy(rules: [Case.rule(Case.host("docs.example"), verdict, for: subject)])
            func decide(_ recorded: [FlowSession], from session: FlowSession = Case.session()) -> Decision {
                Case.decide(Fixture.named("docs.example"), from: .session(session), under: policy, sessions: recorded)
            }
            let nowhere = Case.session(project: nil)
            for decision in [decide([]), decide([nowhere]), decide([nowhere], from: nowhere)] {
                #expect(decision.answer == answer, "\(verdict)")
                #expect(decision.isConfirmed == (verdict == .pass), "\(verdict)")
            }
            // In its own project, the rule is another project's.
            #expect(decide([Case.session()]).reason == .inScope, "\(verdict)")
        }
    }

    // MARK: macOS

    @Test func `macOS on doubtful ground is held to what was said of macOS and let off nothing`() {
        let site = Fixture.named("some.example")
        for strength in AttributionStrength.allCases where strength != .observed {
            let actor = FlowActor.system(strength: strength)
            let answers: [(Verdict, Answer)] = [
                (.pass, Answer(verdict: .pass, reason: .noScope)), (.note, Answer(verdict: .note, reason: .rule)),
                (.hold, Answer(verdict: .hold, reason: .rule)), (.stop, Answer(verdict: .stop, reason: .rule)),
            ]
            for (verdict, answer) in answers {
                let policy = Case.policy(rules: [Case.rule(Case.host("some.example"), verdict, for: .actor(.system))])
                #expect(Case.decide(site, from: actor, under: policy).answer == answer, "\(strength), \(verdict)")
            }
            // A rule for everyone covers it, whoever it is.
            let everyone = Case.policy(rules: [Case.rule(Case.host("some.example"), .pass)])
            #expect(Case.decide(site, from: actor, under: everyone).reason == .rule)
            let scoped = Case.policy(scopes: [Case.scope(owner: .system, onNew: .hold)])
            #expect(Case.decide(site, from: actor, under: scoped).verdict == .hold)
            let paused = Case.policy(paused: [.system])
            #expect(Case.decide(site, from: actor, under: paused).reason == .pausedActor)
        }
    }
}
