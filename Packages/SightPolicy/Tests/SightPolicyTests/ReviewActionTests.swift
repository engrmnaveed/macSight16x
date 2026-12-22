// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Each batch action changes the policy as stated, and the policy it gives does what the action says (policy-engine
/// §9). What a flow then gets is read from the compiled table.
@Suite("Review actions")
struct ReviewActionTests {
    static let service = ScopeEntry(.service(try! ServiceKey("example-packages")))
    static let host = ScopeEntry(.host(Fixture.domain("a.example")))

    static func scope(_ id: Int = 1, project: ProjectID? = nil, onNew: OnNew = .note) -> Scope {
        var scope = CompileCase.scope(id, project: project)
        scope.onNew = onNew
        return scope
    }

    @Test func `add to scope puts each service once in the scope of the actor and project`() throws {
        var bench = try ReviewBench.withServices(scopes: [Self.scope(project: Fixture.project)])
        for host in ["packages.example", "packages-files.example", "a.example"] {
            try bench.note(host)
        }
        #expect(try bench.verdict("packages.example") == .note)
        var expected = bench.policy
        expected.scopes[0].mayReach = [Self.service, Self.host]
        let left = try bench.take(.addToScope)
        #expect(bench.policy.content == expected.content)
        #expect(left.map(\.outcome) == Array(repeating: .decided(.addToScope), count: 3))
        #expect(bench.queue.items.isEmpty)
        for host in ["packages.example", "packages-files.example", "a.example"] {
            #expect(try bench.verdict(host) == .pass, "\(host)")
        }
        #expect(try bench.verdict("b.example") == .note)
    }

    @Test func `with no scope for the project the action makes a copy of the one in effect, or of the preset`() throws {
        var bench = ReviewBench(scopes: [Self.scope()])
        bench.presets = [Fixture.otherAgentActor: .modelOnly]
        try bench.note("a.example")
        try bench.note("a.example", by: Holder.session(1, agent: Fixture.otherAgent))
        try bench.take(.addToScope)
        #expect(bench.policy.scopes.count == 3)
        #expect(bench.policy.scopes[0] == Self.scope())
        let made = bench.policy.scopes.dropFirst()
        #expect(made.map(\.owner) == [Fixture.agentActor, Fixture.otherAgentActor])
        #expect(made.allSatisfy { $0.project == Fixture.project && $0.mayReach.contains(Self.host) })
        #expect(made.map(\.preset) == [.custom, .modelOnly])
        #expect(Set(bench.policy.scopes.map(\.id)).count == 3)
    }

    @Test func `allow for this session gives each live session a grant for the hosts it reached`() throws {
        var bench = try ReviewBench.withServices(scopes: [Self.scope(onNew: .stop)])
        bench.live = [Holder.root(), Holder.root(1)]
        try bench.note("packages.example")
        try bench.note("packages-files.example", by: Holder.session(1))
        try bench.note("a.example", by: Holder.session(2))
        let left = try bench.take(.allowForSession)
        // The session that has ended is not allowed anything, and its item waits on.
        #expect(left.count == 2)
        #expect(bench.queue.items.map(\.record.actor) == [Holder.session(2)])
        let now = bench.flows.clock.now.wall
        #expect(bench.policy.grants.count == 2)
        #expect(bench.policy.grants.allSatisfy {
            $0.kind == .session && $0.issued == now && $0.expires == now.adding(microseconds: Grant.longest)
        })
        #expect(Set(bench.policy.grants.map(\.id)).count == 2)
        #expect(bench.policy.scopes == [Self.scope(onNew: .stop)])
        #expect(try bench.verdict("packages.example") == .pass)
        #expect(try bench.verdict("packages.example", session: Holder.root(1)) == .stop)
        #expect(try bench.verdict("packages-files.example") == .stop)
        #expect(try bench.verdict("packages-files.example", session: Holder.root(1)) == .pass)
    }

    @Test func `allow for one hour gives the actor one grant for each host`() throws {
        var bench = ReviewBench(scopes: [Self.scope(onNew: .stop)])
        try bench.note("a.example")
        try bench.note("a.example", by: Holder.session(1))
        try bench.take(.allowForOneHour)
        let grant = try #require(bench.policy.grants.first)
        #expect(bench.policy.grants.count == 1)
        #expect(grant.subject == .actor(Fixture.agentActor))
        #expect(grant.kind == .untilTime)
        #expect(grant.expires == grant.issued.adding(microseconds: 3600 * PolicyTime.microsecondsPerSecond))
        #expect(try bench.verdict("a.example", session: Holder.root(2)) == .pass)
        bench.flows.clock.advance(seconds: 3599)
        #expect(try bench.verdict("a.example") == .pass)
        bench.flows.clock.advance(seconds: 1)
        #expect(try bench.verdict("a.example") == .stop)
    }

    @Test func `stop these puts each service once in Never for the actor and project`() throws {
        var bench = try ReviewBench.withServices(scopes: [Self.scope(project: Fixture.project)])
        for host in ["packages.example", "packages-files.example", "a.example"] {
            try bench.note(host)
        }
        var expected = bench.policy
        expected.scopes[0].never = [Self.service, Self.host]
        try bench.take(.stop)
        #expect(bench.policy.content == expected.content)
        for host in ["packages.example", "packages-files.example", "a.example"] {
            #expect(try bench.verdict(host) == .stop, "\(host)")
        }
    }

    /// By its domains (policy-engine §8.2). One noted while the list is not known is shown and stopped by its host.
    @Test func `stop these on a service still stops it while the suffix list is not known`() throws {
        var bench = try ReviewBench.withServices()
        try bench.note("packages.example")
        try bench.take(.stop)
        #expect(try bench.verdict("packages.example") == .stop)
        #expect(try bench.verdict("packages.example", suffixes: .notRead) == .stop)
        var unread = ReviewBench()
        unread.compiler = try KnowledgeBaseFixture.compiler(ReviewBench.services, suffixes: .notRead)
        try unread.note("packages.example")
        try unread.take(.stop)
        #expect(try unread.verdict("packages.example", suffixes: .notRead) == .stop)
    }

    @Test func `an action decides the items that offer it and leaves the rest`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        try bench.note("a.example", by: .program)
        let left = try bench.take(.stop)
        #expect(left.map(\.item.record.actor) == [Holder.session()])
        #expect(bench.queue.items.map(\.record.actor) == [.program])
        #expect(throws: ReviewRefusal.notOffered) { try bench.propose(.stop) }
        #expect(throws: ReviewRefusal.notOffered) { try bench.propose(.stop, for: []) }
    }

    /// What the person allowed ends the filter's memory of Keep stopped, which knows hosts and no service.
    @Test(arguments: [ReviewAction.addToScope, .allowForSession, .allowForOneHour])
    func `an allowing action tells the filter which kept stops to end`(_ action: ReviewAction) throws {
        var bench = try ReviewBench.withServices()
        let hold = try bench.flows.wait(bench.flows.flow(to: Fixture.named("packages.example")))
        bench.end(bench.flows.answer(hold, .keepStopped).ends)
        #expect(bench.flows.queue.keptStopCount == 1)
        for change in try bench.propose(action).allowed {
            bench.flows.queue.allow(change)
        }
        #expect(bench.flows.queue.keptStopCount == 0)
        #expect(try bench.propose(.stop).allowed.isEmpty)
    }

    @Test func `against an enclosing session only a grant that names the session helps`() throws {
        var bench = ReviewBench()
        try bench.see(bench.flows.flow(reason: .outerSession))
        #expect(bench.queue.items.map(\.offers) == [[.allowForSession, .stop]])
    }

    /// A grant that ran out does nothing, so an action that gives one clears it away, and Undo puts it back.
    @Test func `an action that gives a grant drops those that had run out, and undo restores the policy`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        try bench.take(.allowForOneHour)
        bench.flows.clock.advance(seconds: 3600)
        try bench.note("b.example")
        let before = bench.policy
        try bench.take(.allowForOneHour)
        #expect(bench.policy.grants.map(\.destination) == [.host(Fixture.domain("b.example"))])
        try bench.undo()
        #expect(bench.policy.content == before.content)
    }

    @Test func `a note from the person's own rule stands whatever is allowed, so nothing is offered`() throws {
        var bench = ReviewBench()
        try bench.see(bench.flows.flow(reason: .rule))
        #expect(bench.queue.items.map(\.offers) == [[]])
    }

    @Test func `what Lockdown stopped can be added to the scope`() throws {
        var bench = ReviewBench(scopes: [Self.scope(project: Fixture.project)])
        bench.policy.mode = .lockdown
        try bench.see(bench.flows.flow(to: Fixture.named("a.example"), reason: .lockdown), .stop)
        #expect(try bench.verdict("a.example") == .stop)
        try bench.take(.addToScope)
        #expect(try bench.verdict("a.example") == .pass)
    }
}
