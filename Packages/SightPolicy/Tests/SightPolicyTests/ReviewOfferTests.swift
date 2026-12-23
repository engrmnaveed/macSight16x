// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What an item offers comes from the policy in force, never from what decided its flows, and an action that would not
/// do what it says is refused with what overrules it (policy-engine §9).
@Suite("Review offers")
struct ReviewOfferTests {
    static let host = ReviewActionTests.host

    static func rule(
        _ verdict: Verdict,
        _ subject: RuleSubject = .actor(Fixture.agentActor),
        _ destination: ScopeEntry = host
    ) -> Rule {
        Rule(id: TableFixture.ruleID(1), subject: subject, destination: destination, verdict: verdict)
    }

    /// A session of another agent, that the example session was started inside.
    static let outer = Holder.root(9, agent: Fixture.otherAgent)

    /// A bench where the example session was started inside a running session of an agent held to one scope.
    static func nested(_ change: (inout Scope) -> Void = { _ in }) -> ReviewBench {
        var scope = CompileCase.scope(9, owner: Fixture.otherAgentActor)
        scope.onNew = .stop
        change(&scope)
        var bench = ReviewBench(scopes: [ReviewActionTests.scope(), scope])
        bench.live.insert(outer)
        bench.chains = [Holder.root(): SessionChain(sessions: [outer], leftOut: 0, isComplete: true)]
        return bench
    }

    // MARK: By the policy

    static let permits: [ReviewAction] = [.addToScope, .allowForSession, .allowForOneHour]

    /// Whatever the reason of the flow was, and whatever became of it.
    @Test(arguments: ReasonCode.allCases)
    func `a place nothing names offers everything, whatever the item says of its flow`(_ reason: ReasonCode) throws {
        var bench = ReviewBench()
        try bench.see(bench.flows.flow(to: Fixture.named("a.example"), reason: reason))
        #expect(bench.offers == [ReviewAction.allCases])
    }

    @Test func `an answer that lasts is not offered while it stands`() throws {
        for (choice, offers) in [
            (HoldChoice.keepStopped, ReviewAction.allCases), (.allowOnce, ReviewAction.allCases),
            (.allowForSession, [.addToScope, .stop]), (.addToScope, [.stop]),
        ] {
            var bench = ReviewBench()
            bench.flows.hold(bench.flows.flow(to: Fixture.named("a.example")))
            if let change = bench.flows.change(choice) {
                bench.policy = bench.policy.applying(change)
            }
            try bench.end(bench.flows.choose(choice).ends)
            #expect(bench.offers == [offers], "\(choice)")
            // The person takes back what they said, and the item offers it again.
            bench.policy = ReviewBench().policy
            #expect(bench.offers == [ReviewAction.allCases], "\(choice)")
        }
    }

    @Test func `a grant that has run out is offered again`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        bench.policy = try bench.change(.allowForOneHour).policy
        #expect(bench.offers == [[.addToScope, .allowForSession, .stop]])
        bench.flows.clock.advance(seconds: 3600)
        #expect(bench.offers == [ReviewAction.allCases])
    }

    static let destinations: [(FlowDestination, [ReviewAction])] = [
        (Places.database, [.addToScope, .stop]), (Places.unheld, []), (Places.nowhere, []),
        (Fixture.at(Fixture.documentationAddress), ReviewAction.allCases),
    ]

    @Test(arguments: destinations)
    func `an item offers nothing that would reach wider than its destination`(
        _ destination: FlowDestination,
        offers: [ReviewAction]
    ) throws {
        // A scope with no entry for this Mac, which every preset has.
        var bench = ReviewBench(scopes: [ReviewActionTests.scope()])
        try bench.see(bench.flows.flow(to: destination))
        #expect(bench.offers == [offers])
    }

    @Test func `an app offers no session, and a program nothing names offers nothing`() throws {
        var bench = ReviewBench(scopes: [CompileCase.scope(1, owner: .app(signature: Holder.app))])
        for actor in [Holder.signedApp, .program] {
            try bench.note("a.example", by: actor)
            bench.flows.clock.advance(seconds: 1)
        }
        #expect(bench.offers == [[.addToScope, .allowForOneHour, .stop], []])
    }

    // MARK: What overrules an action

    /// The person writes a rule after the flow was noted. Rules are read before Never and May reach.
    @Test(arguments: [Verdict.pass, .note, .hold])
    func `stop is refused where the person's own rule decides, and the item waits`(_ verdict: Verdict) throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        #expect(bench.offers == [ReviewAction.allCases])
        let rule = Self.rule(verdict)
        bench.policy.rules = [rule]
        let before = bench.queue
        let id = bench.queue.items[0].id
        #expect(throws: ReviewRefusal.overruled([id: .rule(rule.id)])) { try bench.take(.stop) }
        #expect(bench.queue == before)
        #expect(try bench.verdict("a.example") == verdict)
        #expect(bench.cards[0].lines[0].overruler(of: .stop) == .rule(rule.id))
        #expect(!bench.cards[0].offers.contains(.stop))
        // A Hold is the one the person can answer for a time.
        #expect(bench.offers == [verdict == .hold ? [.allowForSession, .allowForOneHour] : []])
    }

    @Test func `with a stop rule nothing is offered: it is stopped, and stays so`() throws {
        var bench = ReviewBench(rules: [Self.rule(.stop)])
        try bench.note("a.example")
        #expect(bench.offers == [[]])
        #expect(bench.cards[0].lines[0].overruler(of: .stop) == nil)
        #expect(bench.cards[0].lines[0].overruler(of: .allowForSession) == .rule(TableFixture.ruleID(1)))
    }

    /// The person put the place in an earlier list since.
    @Test(arguments: [ScopeList.never, .alwaysAsk])
    func `add to scope is refused where an earlier list names the place`(_ list: ScopeList) throws {
        var scope = ReviewActionTests.scope()
        var bench = ReviewBench(scopes: [scope])
        try bench.note("a.example")
        #expect(bench.offers == [ReviewAction.allCases])
        if list == .never {
            scope.never = [Self.host]
        } else {
            scope.alwaysAsk = [Self.host]
        }
        bench.policy.scopes = [scope]
        let id = bench.queue.items[0].id
        #expect(throws: ReviewRefusal.overruled([id: .list(list)])) { try bench.take(.addToScope) }
        #expect(bench.policy.scopes == [scope])
        #expect(bench.offers == [
            list == .never ? [.allowForSession, .allowForOneHour] : [.allowForSession, .allowForOneHour, .stop],
        ])
    }

    /// Nothing changed in between: an enclosing session stopped a flow that the person's own rule notes.
    @Test func `stop is refused where an enclosing session stopped what the person's rule notes`() throws {
        var bench = Self.nested()
        bench.policy.rules = [Self.rule(.note)]
        try bench.see(bench.flows.flow(to: Fixture.named("a.example"), reason: .outerSession), .stop)
        let id = bench.queue.items[0].id
        #expect(throws: ReviewRefusal.overruled([id: .rule(TableFixture.ruleID(1))])) { try bench.take(.stop) }
        #expect(bench.queue.items.count == 1)
    }

    @Test func `against an enclosing session only a grant that names the session helps`() throws {
        var bench = Self.nested()
        try bench.see(bench.flows.flow(to: Fixture.named("a.example"), reason: .outerSession), .stop)
        #expect(bench.offers == [[.allowForSession, .stop]])
        let line = bench.cards[0].lines[0]
        #expect(line.overruler(of: .addToScope) == .enclosingSession(Self.outer))
        #expect(line.overruler(of: .allowForOneHour) == .enclosingSession(Self.outer))
        // A Stop rule that names the enclosing agent stands even against that.
        bench.policy.rules = [Self.rule(.stop, .actor(Fixture.otherAgentActor))]
        #expect(bench.offers == [[.stop]])
        #expect(bench.cards[0].lines[0].overruler(of: .allowForSession) == .enclosingSession(Self.outer))
    }

    /// A rule for the agent answers first and names no session. The grant still stands against the enclosing one.
    @Test func `a grant that names the session is in effect beside a rule that lets its flow through`() throws {
        var bench = Self.nested()
        try bench.see(bench.flows.flow(to: Fixture.named("a.example"), reason: .outerSession), .stop)
        bench.policy.rules = [Self.rule(.pass)]
        let item = bench.queue.items[0]
        #expect(try bench.verdict(bench.policy, item) == .stop)
        #expect(bench.offers == [[.allowForSession]])
        bench.policy = try bench.change(.allowForSession).policy
        #expect(try bench.verdict(bench.policy, item) == .pass)
        #expect(bench.offers == [[]])
        #expect(bench.cards[0].lines[0].overruler(of: .allowForSession) == nil)
    }

    /// A rule that names the session is no grant for it: what answered the rule here ends with the hour.
    @Test func `an hour's grant that answers a rule on the session leaves the session's grant on offer`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        bench.policy.rules = try [Self.rule(.hold, .session(root: Holder.root()))]
        bench.policy = try bench.change(.allowForOneHour).policy
        #expect(try bench.verdict(bench.policy, bench.queue.items[0]) == .pass)
        #expect(bench.offers == [[.allowForSession]])
        bench.policy = try bench.change(.allowForSession).policy
        #expect(bench.offers == [[]])
    }

    /// Everything the enclosing agent may reach, by a list that names the place, is no limit to what is inside it.
    @Test func `an enclosing session that may reach the place overrules nothing`() throws {
        var bench = Self.nested { $0.mayReach = [Self.host] }
        try bench.note("a.example")
        #expect(bench.offers == [ReviewAction.allCases])
        // Anywhere names nothing: a place that is new to the enclosing agent is still noted.
        bench = Self.nested { $0.mayReach = [ScopeEntry(.anywhere)] }
        try bench.note("a.example")
        #expect(bench.offers == [[.allowForSession, .stop]])
    }

    /// An agent often starts itself. One entry then goes in the scope both sessions are held to.
    @Test func `an agent started inside another session of itself can be given the place in one go`() throws {
        var bench = ReviewBench(scopes: [ReviewActionTests.scope()])
        bench.chains = [Holder.root(): SessionChain(sessions: [Holder.root(1)], leftOut: 0, isComplete: true)]
        try bench.note("a.example")
        #expect(bench.offers == [ReviewAction.allCases])
        try bench.take(.addToScope)
        #expect(try bench.verdict("a.example") == .pass)
    }

    @Test func `with the sessions around it not all known, every scope of the agent must agree`() throws {
        var bench = ReviewBench(scopes: [
            ReviewActionTests.scope(1), ReviewActionTests.scope(2, project: Fixture.project),
        ])
        bench.chains = [Holder.root(): .notKnown]
        try bench.note("a.example")
        #expect(bench.offers == [[.allowForSession, .allowForOneHour, .stop]])
        #expect(bench.cards[0].lines[0].overruler(of: .addToScope) == .otherScope)
        bench.policy.scopes[0].mayReach = [Self.host]
        #expect(bench.offers == [ReviewAction.allCases])
    }

    /// In Watch only a pause and a Stop rule stop anything, so an entry in Never would be a stop in name only.
    @Test func `stop is refused in Watch, and an entry already there does not count`() throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        bench.policy.mode = .watch
        let id = bench.queue.items[0].id
        #expect(throws: ReviewRefusal.overruled([id: .watch])) { try bench.take(.stop) }
        #expect(bench.offers == [Self.permits])
        bench.policy.mode = .guard
        try bench.take(.stop)
        try bench.note("a.example")
        bench.policy.mode = .watch
        #expect(bench.cards[0].lines[0].overruler(of: .stop) == .watch)
        #expect(try bench.verdict("a.example") == .pass)
    }

    // MARK: Several items

    @Test func `an action decides what it can, and says what overrules the rest`() throws {
        var bench = ReviewBench(rules: [Self.rule(.pass)])
        for host in ["a.example", "b.example"] {
            try bench.note(host)
            bench.flows.clock.advance(seconds: 1)
        }
        let ids = bench.queue.items.map(\.id)
        let change = try bench.change(.stop)
        #expect(change.items == [ids[1]])
        #expect(change.overruled == [ids[0]: .rule(TableFixture.ruleID(1))])
        let entries = change.policy.scopes.last?.never
        #expect(entries == [ScopeEntry(.host(Fixture.domain("b.example")))])
        try bench.take(.stop)
        #expect(bench.queue.items.map(\.id) == [ids[0]])
    }

    /// The scope may name the place by now, as one of a category. The item is decided and the scope stays as it is.
    @Test func `what is so already is decided and adds nothing`() throws {
        var bench = try ReviewBench.withServices()
        try bench.note("packages.example")
        #expect(bench.offers == [[.stop]])
        let before = bench.policy
        for action in Self.permits {
            let change = try bench.change(action)
            #expect(change.policy == before)
            // What the person kept stopped there on a prompt still ends.
            #expect(change.allowed.count == 1)
        }
        let left = try bench.take(.addToScope)
        #expect(left.map(\.outcome) == [.decided(.addToScope)])
        #expect(bench.policy == before)
        try bench.undo()
        #expect(bench.queue.items.count == 1)
    }
}
