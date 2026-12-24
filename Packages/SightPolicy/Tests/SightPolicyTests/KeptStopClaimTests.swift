// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Nothing a program says of itself gets it past what the person kept stopped (policy-engine §2, §6): not a name it
/// claims, and not a rule of the person's that only may fit. The evaluator and the queue decide each one here.
@Suite("Kept stops: what a program says of itself")
struct KeptStopClaimTests {
    typealias Case = DecisionCase

    static let session = FlowActor.session(Case.session())
    static let own = Fixture.name("kept.example")
    static let kept = Fixture.destination([own])
    /// The block the kept host's address is in.
    static let block = ScopeEntry.Target.range(Address.range("192.0.2.0/24"))

    /// The kept host's flow, with a server name that is not its own.
    static func claiming(_ server: String = "noted.example") -> FlowDestination {
        Fixture.destination([own, Fixture.name(server, .tlsClientHello)])
    }

    // MARK: A name it claims

    @Test func `a claimed name that a Note rule has does not end a kept stop`() throws {
        let policy = Case.policy(
            scopes: [Case.scope(onNew: .note)], rules: [Case.rule(Case.host("noted.example"), .note)]
        )
        for first in [Self.kept, Self.claiming()] {
            var bench = KeptStopBench(Case.evaluator(policy))
            #expect(bench.fate(of: Self.kept, from: Self.session).fate == .goesThrough)
            try bench.keep(first, from: Self.session)
            let retry = bench.fate(of: Self.claiming(), from: Self.session)
            #expect(retry.decision.answer == Case.Answer(verdict: .note, reason: .rule))
            #expect(retry.fate == .isStopped, "\(first.names.count) names when it was kept")
        }
    }

    /// The server name takes the power to loosen from the flow's own, so the flow is then known by its address alone.
    /// It was kept stopped by its own name all the same.
    @Test(arguments: [session, SignalCase.app])
    func `another server name does not take a retry out of what was kept stopped`(_ actor: FlowActor) throws {
        for (score, verdict) in [(0, Verdict.pass), (3, .note), (6, .hold)] {
            let evaluator = Case.evaluator(Case.policy(scopes: [Case.scope(onNew: .note)]))
            var bench = KeptStopBench(evaluator)
            let hold = try bench.keep(Self.kept, from: actor)
            let retry = bench.fate(of: Self.claiming("any.example"), from: actor, score: score)
            #expect(retry.decision.verdict == (actor == Self.session ? verdict : .pass))
            #expect(retry.fate == .isStopped, "score \(score)")
            #expect(bench.holds.hold(bench.holds.flow(actor, to: Self.claiming())).keptStop?.hold == hold)
        }
    }

    /// The server name comes after the flow's start, so an upload is held by its address, and its retry starts with no
    /// server name.
    @Test func `what a flow claimed when it was held does not narrow what was kept stopped`() throws {
        var bench = KeptStopBench(Case.evaluator(Case.policy(scopes: [Case.scope(onNew: .note)])))
        try bench.keep(Self.claiming(), from: Self.session)
        for retry in [Self.kept, Self.claiming(), Self.claiming("other.example"), Self.claiming("kept.example")] {
            #expect(bench.fate(of: retry, from: Self.session).fate == .isStopped, "\(retry.names)")
        }
    }

    /// Flows of several names wait on one hold where each claims another, and each was kept stopped.
    @Test func `every flow that waited on the hold is covered by its own name`() throws {
        var bench = KeptStopBench(Case.evaluator(Case.policy(scopes: [Case.scope(onNew: .note)])))
        let server = Fixture.name("noted.example", .tlsClientHello)
        let names = ["a.example", "b.example", "c.example"]
        let holds = try names.map { name in
            try bench.holds.wait(
                bench.holds.flow(Self.session, to: Fixture.destination([Fixture.name(name), server]))
            )
        }
        #expect(Set(holds).count == 1)
        bench.holds.answer(holds[0], .keepStopped)
        #expect(bench.holds.queue.keptStopCount == 1)
        for name in names {
            #expect(bench.fate(of: Fixture.named(name), from: Self.session).fate == .isStopped, "\(name)")
        }
    }

    @Test func `with no app connected a retry that claims a name is stopped, not passed by the default`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(Holder.signedApp, to: Self.kept))
        bench.answer(hold, .keepStopped)
        bench.setSight(.noApp)
        #expect(bench.hold(bench.flow(Holder.signedApp, to: Self.claiming())).keptStop?.hold == hold)
    }

    /// The same flow with no claim would have shared the prompt. Left to wait, an app's would pass by the default.
    @Test func `the answer ends a hold that waits under its address for a claimed name`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(Holder.signedApp, to: Self.kept))
        let claimed = try bench.wait(bench.flow(Holder.signedApp, to: Self.claiming()))
        let other = try bench.wait(bench.flow(Holder.signedApp, to: Fixture.named("other.example")))
        #expect(Set([named, claimed, other]).count == 3)
        let reply = bench.answer(named, .keepStopped)
        #expect(reply.ends.map(\.hold) == [named, claimed])
        #expect(reply.ends.allSatisfy { $0.ending == .keptStopped })
        #expect(bench.queue.prompt?.hold == other && bench.queue.count == 1)
    }

    /// Nobody has answered for the address itself, so the person is asked about it.
    @Test func `the answer leaves a hold on which a flow waits that it does not cover`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(Holder.signedApp, to: Self.kept))
        let claimed = try bench.wait(bench.flow(Holder.signedApp, to: Self.claiming()))
        let bare = bench.flow(Holder.signedApp, to: Fixture.at(Fixture.documentationAddress))
        #expect(try bench.wait(bare) == claimed)
        #expect(bench.answer(named, .keepStopped).ends.map(\.hold) == [named])
        #expect(bench.queue.prompt?.hold == claimed)
    }

    // MARK: A rule that only may fit

    /// A Note rule that may fit a flow and is not certain to, where nothing the person said lets the flow through.
    struct MayFit: CustomTestStringConvertible {
        let testDescription: String
        let rule: Rule
        let destination: FlowDestination
        var actor = KeptStopClaimTests.session
        var sessions = [Case.session()]

        var bench: KeptStopBench {
            let policy = Case.policy(scopes: [Case.scope(onNew: .note)], rules: [rule])
            return try! KeptStopBench(PolicyEvaluator(
                HoldFloorTieTests.compiler.compile(policy, sessions: sessions)
            ))
        }
    }

    static let mayFit: [MayFit] = [
        MayFit(
            testDescription: "a name that only an answer to a lookup gave",
            rule: Case.rule(Case.host("noted.example"), .note),
            destination: Fixture.destination([own, Fixture.name("noted.example", .dnsAnswer)])
        ),
        MayFit(
            testDescription: "a rule for the agent in a project, and a session whose project is not known",
            rule: Case.rule(.anywhere, .note, for: Fixture.projectSubject),
            destination: kept,
            actor: .session(Case.session(project: nil)),
            sessions: [Case.session(project: nil)]
        ),
        MayFit(
            testDescription: "a rule on a category, and a name another service has beneath it",
            rule: Case.rule(.category(.modelProviders), .note),
            destination: Fixture.named("x.models.cloud.example")
        ),
        MayFit(
            testDescription: "a rule on a block, and an address that is not known",
            rule: Case.rule(block, .note),
            destination: Fixture.destination([own], address: nil),
            actor: SignalCase.app
        ),
        MayFit(
            testDescription: "a rule on macOS, and a flow that is macOS's on weak ground",
            rule: Case.rule(.anywhere, .note, for: .actor(.system)),
            destination: kept,
            actor: .system(strength: .incomplete)
        ),
    ]

    @Test(arguments: mayFit)
    func `a rule that only may fit does not end a kept stop`(_ one: MayFit) throws {
        var bench = one.bench
        try bench.keep(one.destination, from: one.actor)
        let retry = bench.fate(of: one.destination, from: one.actor)
        #expect(retry.decision.answer == Case.Answer(verdict: .note, reason: .rule), "\(retry.decision.summary)")
        #expect(!retry.decision.isConfirmed)
        #expect(retry.fate == .isStopped)
    }

    // MARK: An entry of a scope that only may be the session's

    /// Of two scopes that let the flow through, one by the person's entry and one because nothing was noticed, nobody
    /// can say which the session is under. The first of them is named.
    @Test func `an entry in one of several scopes does not end a kept stop`() throws {
        let reaching = [Case.host("kept.example")]
        for scopes in [
            [Case.scope(1, mayReach: reaching), Case.scope(2, project: Fixture.project, onNew: .note)],
            [Case.scope(1, onNew: .note), Case.scope(2, project: Fixture.project, mayReach: reaching)],
        ] {
            for session in [Case.session(project: nil), Case.session(isComplete: false)] {
                var bench = KeptStopBench(Case.evaluator(Case.policy(scopes: scopes), sessions: [session]))
                try bench.keep(Self.kept, from: .session(session))
                let retry = bench.fate(of: Self.kept, from: .session(session))
                #expect(retry.decision.verdict == .pass)
                #expect(retry.fate == .isStopped, "\(retry.decision.summary)")
            }
        }
    }

    // MARK: What the person did say

    /// What the person's own word surely lets through is not stopped, whatever else only may fit beside it.
    @Test func `a sure word of the person's lets a retry through beside a claim`() throws {
        let noted = Case.rule(Case.host("noted.example"), .note, id: 1)
        let policies: [(String, Policy)] = [
            ("an entry on its address", Case.policy(scopes: [Case.scope(mayReach: [Self.block])], rules: [noted])),
            ("a rule on its address", Case.policy(rules: [noted, Case.rule(Self.block, .pass, id: 2)])),
            ("a rule on anywhere", Case.policy(rules: [noted, Case.rule(.anywhere, .note, id: 2)])),
            ("Watch", Case.policy(.watch, rules: [noted])),
            ("both scopes", Case.policy(scopes: [
                Case.scope(1, mayReach: [Self.block]), Case.scope(2, project: Fixture.project, mayReach: [Self.block]),
            ], rules: [noted])),
        ]
        for (what, policy) in policies {
            for project in [Fixture.project, nil] {
                let session = Case.session(project: project)
                var bench = KeptStopBench(Case.evaluator(policy, sessions: [session]))
                try bench.keep(Self.kept, from: .session(session))
                for retry in [Self.kept, Self.claiming()] {
                    let (fate, decision) = bench.fate(of: retry, from: .session(session))
                    #expect(fate == .goesThrough, "\(what), \(retry.names.count) names: \(decision.summary)")
                }
            }
        }
    }

    /// Policies whose rule holds one kind of flow to the kept host, and that let the others through by something wider.
    static let wider: [(String, @Sendable (Rule) -> Policy)] = [
        ("a Note rule on anywhere", { Case.policy(rules: [$0, Case.rule(.anywhere, .note, id: 2)]) }),
        ("a Note rule on its domain", { held in
            Case.policy(rules: [held, Case.rule(.domain(Fixture.domain("kept.example")), .note, id: 2)])
        }),
        ("an entry on its block", { Case.policy(scopes: [Case.scope(mayReach: [block])], rules: [$0]) }),
        ("an entry on anywhere", { Case.policy(scopes: [Case.scope(mayReach: [.anywhere])], rules: [$0]) }),
    ]

    /// The filter does not know that the answer came last. The policy is the same throughout.
    @Test(arguments: wider.indices)
    func `a rule or an entry that is older and wider outranks the answer, with a claim or without`(
        _ index: Int
    ) throws {
        let (what, policy) = Self.wider[index]
        let atPort = ScopeEntry(Case.host("kept.example"), ports: PortRange(22))
        let held = [
            (Case.rule(Case.host("asked.example"), .hold), Self.claiming("asked.example")),
            (
                Rule(id: TableFixture.ruleID(1), subject: .everyone, destination: atPort, verdict: .hold),
                Places.host("kept.example", port: 22)
            ),
        ]
        for (rule, first) in held {
            var bench = KeptStopBench(Case.evaluator(policy(rule)))
            #expect(bench.fate(of: first, from: Self.session).fate == .isAskedAbout, "\(what)")
            try bench.keep(first, from: Self.session)
            #expect(bench.fate(of: first, from: Self.session).fate == .isStopped, "\(what)")
            let retry = bench.fate(of: Self.kept, from: Self.session)
            #expect(retry.fate == .goesThrough, "\(what): \(retry.decision.summary)")
        }
    }
}
