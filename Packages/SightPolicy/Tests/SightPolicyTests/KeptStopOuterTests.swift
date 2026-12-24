// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the person kept stopped, for a session inside another (policy-engine §2, §6): the limits of the session around
/// it are weighed against what lets the flow through, and not against what a program's claim has made of it.
@Suite("Kept stops: a session inside another")
struct KeptStopOuterTests {
    typealias Case = DecisionCase

    static let around = TableFixture.root(pid: 9)
    static let inside = Case.session(inside: [around])
    /// Reaches the kept host by its address, whatever server name a flow gives.
    static let reaching = Case.scope(mayReach: [KeptStopClaimTests.block])
    /// Notes all that the agent does in the other project.
    static let elsewhere = try! Case.rule(
        .anywhere, .note, id: 1, for: .agentInProject(agent: Fixture.agent, project: TableFixture.otherProject)
    )
    static let byOuter = Case.Answer(verdict: .note, reason: .outerSession)
    static let byRule = Case.Answer(verdict: .note, reason: .rule)

    /// A bench where the person kept the inner session's flow to the kept host stopped. The table knows the project of
    /// the inner session, and `project` as that of the one around it.
    static func bench(rules: [Rule], around project: ProjectID?) throws -> KeptStopBench {
        let policy = Case.policy(scopes: [reaching], rules: rules)
        var bench = KeptStopBench(Case.evaluator(policy, sessions: [inside, Case.session(around, project: project)]))
        try bench.keep(KeptStopClaimTests.kept, from: .session(inside))
        return bench
    }

    /// The entry covers the flow, and a rule that may fit the session around it notes it, so it is stopped. A claimed
    /// name brings both a Note by one and the same rule, and the flow's own is then the one named.
    @Test func `a claimed name does not hide the limits of the session around it`() throws {
        var bench = try Self.bench(rules: [
            Self.elsewhere, Case.rule(Case.host("noted.example"), .note, id: 2, for: Fixture.projectSubject),
        ], around: nil)
        let silent = bench.fate(of: KeptStopClaimTests.kept, from: .session(Self.inside))
        #expect(silent.decision.answer == Self.byOuter)
        #expect(silent.fate == .isStopped)
        let claiming = bench.fate(of: KeptStopClaimTests.claiming(), from: .session(Self.inside))
        #expect(claiming.decision.answer == Self.byRule, "\(claiming.decision.summary)")
        #expect(claiming.fate == .isStopped)
    }

    /// The rule surely notes the session around it. It says nothing of the flow's own, until the flow gives a project
    /// that is not the one the table has: then it may fit that as well.
    @Test func `a project it gives does not hide the limits of the session around it`() throws {
        var bench = try Self.bench(rules: [Self.elsewhere], around: TableFixture.otherProject)
        let silent = bench.fate(of: KeptStopClaimTests.kept, from: .session(Self.inside))
        #expect(silent.decision.answer == Self.byOuter)
        #expect(silent.fate == .isStopped)
        for given in [TableFixture.otherProject, ProjectID(rawValue: Fixture.id(0xEE))] {
            let session = Case.session(inside: [Self.around], project: given)
            let claiming = bench.fate(of: KeptStopClaimTests.kept, from: .session(session))
            #expect(claiming.decision.answer == Self.byRule, "\(claiming.decision.summary)")
            #expect(claiming.fate == .isStopped)
        }
    }

    /// The entry covers the host wherever it is, and a rule may note the place where it is. For a session by itself the
    /// entry is enough. One around it may be held to that Note, and a program could hide the address as well.
    @Test func `a session inside another can be stopped though its program claims nothing`() throws {
        let policy = Case.policy(
            scopes: [Case.scope(mayReach: [Case.host("kept.example")])],
            rules: [Case.rule(KeptStopClaimTests.block, .note)]
        )
        let hidden = Fixture.destination([KeptStopClaimTests.own], address: nil)
        for (session, fate) in [(Case.session(), KeptStopBench.Fate.goesThrough), (Self.inside, .isStopped)] {
            let known = [session, Case.session(Self.around)]
            var bench = KeptStopBench(Case.evaluator(policy, sessions: known))
            try bench.keep(hidden, from: .session(session))
            let retry = bench.fate(of: hidden, from: .session(session))
            #expect(retry.decision.answer == Self.byRule && !retry.decision.isConfirmed)
            #expect(retry.fate == fate, "\(retry.decision.summary)")
        }
    }

    /// The person's rule for everyone surely covers the flow, and asks no more of the session around it.
    @Test func `a rule for everyone lets a retry through, whatever sessions are around it`() throws {
        for (verdict, target) in [(Verdict.note, ScopeEntry.Target.anywhere), (.pass, Case.host("kept.example"))] {
            var bench = try Self.bench(rules: [Case.rule(target, verdict)], around: nil)
            let retry = bench.fate(of: KeptStopClaimTests.kept, from: .session(Self.inside))
            #expect(retry.decision.answer == Case.Answer(verdict: verdict, reason: .rule))
            #expect(retry.fate == .goesThrough)
        }
    }

    /// Each of the two rests on a rule of its own, and the outer session is named (§2).
    @Test func `a rule of its own does not outrank a Note of the session around it`() throws {
        let other = try Case.rule(.anywhere, .note, id: 3, for: .session(root: Self.around))
        var bench = try Self.bench(rules: [Case.rule(.anywhere, .note, id: 2), other], around: nil)
        let retry = bench.fate(of: KeptStopClaimTests.kept, from: .session(Self.inside))
        #expect(retry.decision.answer == Self.byOuter)
        #expect(retry.fate == .isStopped)
    }
}
