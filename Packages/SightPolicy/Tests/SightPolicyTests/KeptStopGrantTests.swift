// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a live grant for something else does beside a kept stop (policy-engine §6). It answers every Hold rule on the
/// way, also one that only may fit, and a wider rule beneath then lets the flow through. The grant is what did it.
@Suite("Kept stops: a grant for something else")
struct KeptStopGrantTests {
    typealias Case = DecisionCase

    static let address = Grant.Destination.address(Fixture.documentationAddress)

    /// The person's wider rules, each of which surely covers the kept host's flow, whatever server name it gives.
    static let wide = [Case.rule(.anywhere, .note, id: 2), Case.rule(KeptStopClaimTests.block, .pass, id: 2)]

    static func grant(_ destination: Grant.Destination, for subject: Grant.Subject) -> Grant {
        try! Grant(
            id: TableFixture.grantID(1), subject: subject, destination: destination, kind: .untilTime,
            issued: TableFixture.issued, expires: TableFixture.issued.adding(microseconds: 3_600_000_000)
        )
    }

    /// A Hold rule that surely covers a flow to the kept host, and the same flow with something said of it that leaves
    /// the rule one that only may fit.
    struct Said: CustomTestStringConvertible {
        let testDescription: String
        let rule: Rule
        let retry: FlowDestination
        let session: FlowSession
    }

    static let said = [
        Said(
            testDescription: "a server name that is not its own",
            rule: Case.rule(Case.host("kept.example"), .hold),
            retry: KeptStopClaimTests.claiming("made-up.example"),
            session: Case.session()
        ),
        Said(
            testDescription: "another project than the one the table has for its session",
            rule: Case.rule(.anywhere, .hold, for: Fixture.projectSubject),
            retry: KeptStopClaimTests.kept,
            session: Case.session(project: TableFixture.otherProject)
        ),
    ]

    /// The program can go to that address without a name, since the person allowed it. What it makes up must not be
    /// what frees the host.
    @Test(arguments: said, [Fixture.grantSession, .actor(Fixture.agentActor)])
    func `with a grant for the address, nothing a program says frees a host that was kept stopped`(
        _ said: Said, _ subject: Grant.Subject
    ) throws {
        for wide in Self.wide {
            for grants in [[], [Self.grant(Self.address, for: subject)]] {
                let policy = Case.policy(rules: [said.rule, wide], grants: grants)
                var bench = KeptStopBench(Case.evaluator(policy))
                try bench.keep(KeptStopClaimTests.kept, from: KeptStopClaimTests.session)
                let plain = bench.fate(of: KeptStopClaimTests.kept, from: KeptStopClaimTests.session)
                #expect(plain.fate == .isStopped, "\(plain.decision.summary)")
                let retry = bench.fate(of: said.retry, from: .session(said.session))
                #expect(retry.fate == .isStopped, "\(grants.count) grants: \(retry.decision.summary)")
            }
        }
    }

    /// Watch stops only for a pause and the person's Stop rules, whatever a grant would have had to answer in Guard.
    @Test(arguments: said, [Fixture.grantSession, .actor(Fixture.agentActor)])
    func `in Watch a host that was kept stopped goes through, with a grant for its address too`(
        _ said: Said, _ subject: Grant.Subject
    ) throws {
        for wide in Self.wide {
            let grants = [Self.grant(Self.address, for: subject)]
            var bench = KeptStopBench(Case.evaluator(Case.policy(.watch, rules: [said.rule, wide], grants: grants)))
            try bench.keep(KeptStopClaimTests.kept, from: KeptStopClaimTests.session)
            for (retry, session) in [(KeptStopClaimTests.kept, Case.session()), (said.retry, said.session)] {
                let watched = bench.fate(of: retry, from: .session(session))
                #expect(watched.decision.answer == Case.Answer(verdict: .pass, reason: .watch))
                #expect(watched.fate == .goesThrough, "\(watched.decision.summary)")
            }
        }
    }

    /// The other way round: the address was kept stopped, and the person allowed a host there. The grant lets it
    /// through, though the wider rule gives the reason.
    @Test func `a grant for a host at a kept address lets it through past a Hold rule that only may fit`() throws {
        for wide in Self.wide {
            let policy = Case.policy(
                rules: [Case.rule(.anywhere, .hold, for: Fixture.projectSubject), wide],
                grants: [Case.grant("neighbor.example")]
            )
            let session = FlowActor.session(Case.session(project: nil))
            var bench = KeptStopBench(Case.evaluator(policy, sessions: [Case.session(project: nil)]))
            try bench.keep(KeptStopAddressTests.address, from: session)
            let allowed = bench.fate(of: KeptStopAddressTests.neighbor, from: session)
            #expect(allowed.fate == .goesThrough, "\(allowed.decision.summary)")
            #expect(allowed.decision.answer == Case.Answer(verdict: wide.verdict, reason: .rule))
            #expect(bench.fate(of: Fixture.named("other.example"), from: session).fate == .isStopped)
        }
    }

    /// A Note stands beside a grant (§2). The person has allowed the host, but what notes the flow gives the verdict.
    @Test func `a grant for a host at a kept address does not free it where something else notes it`() throws {
        let inside = Case.session(inside: [KeptStopOuterTests.around])
        let around = try Case.rule(.anywhere, .note, id: 1, for: .session(root: KeptStopOuterTests.around))
        let neighbor = Fixture.destination([
            Fixture.name("neighbor.example"), Fixture.name("noted.example", .tlsClientHello),
        ])
        for (rule, session, retry) in [
            (Case.rule(Case.host("noted.example"), .note), Case.session(), neighbor),
            (around, inside, KeptStopAddressTests.neighbor),
        ] {
            let policy = Case.policy(rules: [rule], grants: [
                Case.grant("neighbor.example", for: .actor(Fixture.agentActor)),
            ])
            let known = [session, Case.session(KeptStopOuterTests.around)]
            var bench = KeptStopBench(Case.evaluator(policy, sessions: known))
            try bench.keep(KeptStopAddressTests.address, from: .session(session))
            let allowed = bench.fate(of: retry, from: .session(session))
            #expect(allowed.decision.verdict == .note && allowed.fate == .isStopped, "\(allowed.decision.summary)")
        }
    }

    /// The project it gives leaves the Hold rule one that only may fit, and the grant answers it. But the grant is not
    /// what lets the flow through then: the session around it has a Note by a rule of its own.
    @Test func `another project does not free a host at a kept address that a session around it notes`() throws {
        let policy = try Case.policy(rules: [
            Case.rule(.anywhere, .note, id: 1, for: .session(root: KeptStopOuterTests.around)),
            Case.rule(.anywhere, .hold, id: 2, for: Fixture.projectSubject),
            Case.rule(.anywhere, .note, id: 3),
        ], grants: [Case.grant("neighbor.example", for: .actor(Fixture.agentActor))])
        let known = [KeptStopOuterTests.inside, Case.session(KeptStopOuterTests.around)]
        for project in [Fixture.project, TableFixture.otherProject] {
            var bench = KeptStopBench(Case.evaluator(policy, sessions: known))
            try bench.keep(KeptStopAddressTests.address, from: .session(KeptStopOuterTests.inside))
            let session = Case.session(inside: [KeptStopOuterTests.around], project: project)
            let allowed = bench.fate(of: KeptStopAddressTests.neighbor, from: .session(session))
            #expect(allowed.decision.answer == KeptStopOuterTests.byOuter)
            #expect(allowed.fate == .isStopped, "\(allowed.decision.summary)")
        }
    }

    /// The document says so (§6). One rule notes both sessions. The outer one is named while the grant answers for the
    /// inner one, and the Note is the inner one's own once the Hold rule only may fit it.
    @Test func `where one rule notes both sessions, another project frees the host that was allowed and no other`(
    ) throws {
        let policy = Case.policy(rules: [
            Case.rule(.anywhere, .hold, id: 1, for: Fixture.projectSubject), Case.rule(.anywhere, .note, id: 2),
        ], grants: [Case.grant("neighbor.example", for: .actor(Fixture.agentActor))])
        let known = [
            KeptStopOuterTests.inside, Case.session(KeptStopOuterTests.around, project: TableFixture.otherProject),
        ]
        for (project, fate) in [
            (Fixture.project, KeptStopBench.Fate.isStopped), (TableFixture.otherProject, .goesThrough),
        ] {
            var bench = KeptStopBench(Case.evaluator(policy, sessions: known))
            try bench.keep(KeptStopAddressTests.address, from: .session(KeptStopOuterTests.inside))
            let session = FlowActor.session(Case.session(inside: [KeptStopOuterTests.around], project: project))
            let allowed = bench.fate(of: KeptStopAddressTests.neighbor, from: session)
            #expect(allowed.fate == fate, "\(allowed.decision.summary)")
            for other in [KeptStopAddressTests.address, Fixture.named("other.example")] {
                #expect(bench.fate(of: other, from: session).fate == .isStopped)
            }
        }
    }

    /// The document says so (§6). A grant for the agent answers the Hold of the session around it, and one that names
    /// the session stands against it. The person's rule for everyone then covers the flow, with nothing claimed.
    @Test func `a grant for the address answers for a session around it, and a wider rule lets the host through`(
    ) throws {
        let inside = Case.session(inside: [KeptStopOuterTests.around])
        let held = try Case.rule(
            Case.host("kept.example"), .hold, id: 1, for: .session(root: KeptStopOuterTests.around)
        )
        let grants = [Fixture.grantSession, .actor(Fixture.agentActor)].map { [Self.grant(Self.address, for: $0)] }
        for (grants, fate) in [([], KeptStopBench.Fate.isStopped)] + grants.map({ ($0, .goesThrough) }) {
            for wide in Self.wide {
                let policy = Case.policy(rules: [held, wide], grants: grants)
                let known = [inside, Case.session(KeptStopOuterTests.around)]
                var bench = KeptStopBench(Case.evaluator(policy, sessions: known))
                try bench.keep(KeptStopClaimTests.kept, from: .session(inside))
                let retry = bench.fate(of: KeptStopClaimTests.kept, from: .session(inside))
                #expect(retry.fate == fate, "\(retry.decision.summary)")
            }
        }
    }

    /// The grant has no part in it where no Hold rule stood in the way.
    @Test func `a wider rule lets a kept host through where no Hold rule had to be answered`() throws {
        for wide in Self.wide {
            let policy = Case.policy(rules: [wide], grants: [Self.grant(Self.address, for: Fixture.grantSession)])
            var bench = KeptStopBench(Case.evaluator(policy))
            try bench.keep(KeptStopClaimTests.kept, from: KeptStopClaimTests.session)
            for retry in [KeptStopClaimTests.kept, KeptStopClaimTests.claiming()] {
                #expect(bench.fate(of: retry, from: KeptStopClaimTests.session).fate == .goesThrough)
            }
        }
    }
}
