// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The finer points of how the policy in force is read for an item (policy-engine §2, §8.2, §9).
@Suite("Review: how the policy is read")
struct ReviewReadingTests {
    static func bench(_ mayReach: ScopeEntry.Target) -> ReviewBench {
        ReviewBench(scopes: [CompileCase.scope(1, mayReach: [ScopeEntry(mayReach)])])
    }

    // MARK: Domains

    @Test func `a domain in May reach covers the names under it`() throws {
        var bench = Self.bench(.domain(Fixture.domain("a.example")))
        try bench.note("b.a.example")
        #expect(bench.offers == [[.stop]])
    }

    /// With the suffix list not known such an entry is held as the exact host, so what is under it is still noted.
    @Test func `with the suffix list not known a domain in May reach covers its own name only`() throws {
        var bench = Self.bench(.domain(Fixture.domain("a.example")))
        bench.compiler = try KnowledgeBaseFixture.compiler(ReviewBench.services, suffixes: .notRead)
        for host in ["a.example", "b.a.example"] {
            try bench.note(host)
            bench.flows.clock.advance(seconds: 1)
        }
        #expect(bench.offers == [[.stop], ReviewAction.allCases])
        try bench.take(.addToScope)
        #expect(try bench.verdict("b.a.example") == .pass)
    }

    /// A name under a Hold rule's domain is then held at least, but whatever is read later may still stop it.
    @Test func `with the suffix list not known stop stands against a hold rule on a domain above the host`() throws {
        var bench = ReviewBench(rules: [
            ReviewOfferTests.rule(.hold, .everyone, ScopeEntry(.domain(Fixture.domain("a.example")))),
        ])
        try bench.note("b.a.example")
        #expect(bench.offers == [[.allowForSession, .allowForOneHour]])
        bench.compiler = try KnowledgeBaseFixture.compiler(ReviewBench.services, suffixes: .notRead)
        #expect(bench.offers == [[.allowForSession, .allowForOneHour, .stop]])
        try bench.take(.stop)
        #expect(try bench.verdict("b.a.example") == .stop)
    }

    /// No table holds such an entry, so it lets nothing through whatever the scope says.
    @Test func `a public suffix in May reach covers nothing`() throws {
        var bench = Self.bench(.domain(Fixture.domain("co.uk")))
        try bench.note("a.co.uk")
        #expect(bench.offers == [ReviewAction.allCases])
    }

    /// Another service's name beneath its domain, and a customer's page on a shared one, pass by nothing in the scope,
    /// so the person can still let them through; and it is that service, and that page, which are then added.
    @Test func `a service in May reach covers no name beneath its domain that is another's`() throws {
        var bench = Self.bench(SuffixListNotKnownTests.service("example-cloud"))
        bench.compiler = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting)
        for host in ["api.cloud.example", "x.models.cloud.example", "customer.pages.cloud.example"] {
            try bench.note(host)
            bench.flows.clock.advance(seconds: 1)
        }
        #expect(bench.offers == [[.stop], ReviewAction.allCases, ReviewAction.allCases])
        try bench.take(.addToScope)
        let verdicts = try ["y.models.cloud.example", "customer.pages.cloud.example", "other.pages.cloud.example"]
            .map { try bench.verdict($0) }
        #expect(verdicts == [.pass, .pass, .note])
    }

    /// Held at least by the entry on the service, and not decided by it: a Never read later may still stop it.
    @Test func `an entry that holds a service overrules no Stop at another's name beneath its domain`() throws {
        var bench = ReviewBench(rules: [
            ReviewOfferTests.rule(.hold, .everyone, ScopeEntry(SuffixListNotKnownTests.service("example-cloud"))),
        ])
        bench.compiler = try KnowledgeBaseFixture.compiler(KnowledgeBaseFixture.nesting)
        for host in ["api.cloud.example", "x.models.cloud.example"] {
            try bench.note(host)
            bench.flows.clock.advance(seconds: 1)
        }
        #expect(bench.offers == [
            [.allowForSession, .allowForOneHour],
            [.allowForSession, .allowForOneHour, .stop],
        ])
    }

    // MARK: Several scopes and sessions

    /// It is stopped only while it is not known which scope the session is under, which its own scope does not say.
    @Test func `a stop by another project's scope does not count as one by the session's own`() throws {
        var other = ReviewActionTests.scope(2, project: TableFixture.otherProject)
        other.never = [ReviewOfferTests.host]
        let bench = ReviewBench(scopes: [ReviewActionTests.scope(1), other])
        var (inChain, inNoProject) = (bench, bench)
        inChain.chains = [Holder.root(): .notKnown]
        inNoProject.projects = [Holder.root(): .unknown(.notReported)]
        for start in [inChain, inNoProject] {
            var bench = start
            try bench.note("a.example")
            #expect(try bench.verdict("a.example") == .stop)
            #expect(bench.offers == [[.allowForSession, .allowForOneHour, .stop]])
            #expect(bench.cards[0].lines[0].overruler(of: .addToScope) == .otherScope)
            try bench.take(.stop)
            (bench.chains, bench.projects) = ([:], [:])
            #expect(try bench.verdict("a.example") == .stop)
        }
    }

    /// The rule's project may be the session's own, so the rule is a floor: what it stops or holds stays so, and it
    /// lets nothing through that the agent's scopes note.
    @Test func `a rule for a project only tightens for a session whose project is not known`() throws {
        let subject = try RuleSubject.agentInProject(agent: Fixture.agent, project: TableFixture.otherProject)
        let offers: [Verdict: [ReviewAction]] = [
            .stop: [],
            .hold: [.allowForSession, .allowForOneHour, .stop],
            .pass: ReviewAction.allCases,
        ]
        for (verdict, offered) in offers {
            var bench = ReviewBench(
                scopes: [ReviewActionTests.scope()], rules: [ReviewOfferTests.rule(verdict, subject)]
            )
            bench.projects = [Holder.root(): .unknown(.notReported)]
            try bench.note("a.example")
            #expect(try bench.verdict("a.example") == (verdict == .pass ? .note : verdict))
            #expect(bench.offers == [offered], "\(verdict)")
        }
    }

    @Test func `of several enclosing sessions that refuse, the strictest is named, and the nearest of equals`() throws {
        let agents = (0 ..< 3).map { AgentKey(rawValue: "outer-\($0)") }
        let roots = agents.map { Holder.root(9, agent: $0) }
        for (settings, named) in [([OnNew.note, .stop, .stop], 1), ([.hold, .hold, .note], 0)] {
            let scopes = try zip(agents, settings).enumerated().map { index, outer in
                var scope = try CompileCase.scope(index + 2, owner: .agent(key: outer.0))
                scope.onNew = outer.1
                return scope
            }
            var bench = ReviewBench(scopes: [ReviewActionTests.scope()] + scopes)
            bench.live.formUnion(roots)
            bench.chains = [Holder.root(): SessionChain(sessions: roots, leftOut: 0, isComplete: true)]
            try bench.note("a.example")
            #expect(bench.cards[0].lines[0].overruler(of: .addToScope) == .enclosingSession(roots[named]))
        }
    }

    /// Everything of macOS and every app is under one scope or none, and an app needs none to pass.
    @Test func `a flow of an app with no scope passes, so there is only a stop to offer`() throws {
        var bench = ReviewBench()
        try bench.note("a.example", by: Holder.signedApp)
        #expect(bench.offers == [[.stop]])
        try bench.take(.stop)
        #expect(bench.policy.scopes.map(\.owner) == [.app(signature: Holder.app)])
        #expect(bench.policy.scopes.map(\.never) == [[ReviewOfferTests.host]])
    }
}
