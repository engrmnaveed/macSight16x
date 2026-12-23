// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// An action is worked out on the policy in force when it is stored, so nothing the person did meanwhile is lost
/// (policy-engine §9).
@Suite("Review actions and what changes meanwhile")
struct ReviewOrderTests {
    static func bench() throws -> ReviewBench {
        var bench = ReviewBench(scopes: [ReviewActionTests.scope()])
        for host in ["a.example", "b.example"] {
            try bench.note(host)
            bench.flows.clock.advance(seconds: 1)
        }
        return bench
    }

    /// The person pauses the agent while an action is on its way to be stored.
    @Test(arguments: ReviewAction.allCases)
    func `a pause given meanwhile stands`(_ action: ReviewAction) throws {
        var bench = try Self.bench()
        let proposal = try bench.propose(action)
        let early = try bench.queue.change(bench.policy, by: proposal)
        #expect(early.isCurrent(for: bench.policy))
        bench.policy.paused.actors = [Fixture.agentActor]
        bench.policy.generation += 1
        // What was worked out before the pause may not be stored any more.
        #expect(!early.isCurrent(for: bench.policy))
        try bench.store(proposal)
        #expect(bench.policy.paused.actors == [Fixture.agentActor])
        #expect(try bench.verdict("a.example") == .stop)
        try bench.undo()
        #expect(bench.policy.paused.actors == [Fixture.agentActor])
        bench.policy.paused = .none
        #expect(try bench.verdict("a.example") == .note)
    }

    @Test func `a pause given while a hold is answered stands`() throws {
        var bench = ReviewBench()
        bench.flows.hold(bench.flows.flow(to: Fixture.named("a.example")))
        let change = try #require(bench.flows.change(.addToScope))
        bench.policy.paused.allAgents = true
        try bench.policy.store(bench.policy.applying(change))
        #expect(bench.policy.paused.allAgents)
        #expect(bench.policy.scopes.count == 1)
    }

    @Test func `of two quick actions neither undoes the other`() throws {
        var bench = try Self.bench()
        let ids = bench.queue.items.map(\.id)
        // Both are asked for before the first is stored.
        let stop = try bench.propose(.stop, for: [ids[0]])
        let add = try bench.propose(.addToScope, for: [ids[1]])
        try bench.store(stop)
        try bench.store(add)
        #expect(bench.queue.items.isEmpty)
        #expect(try bench.verdict("a.example") == .stop)
        #expect(try bench.verdict("b.example") == .pass)
        try bench.undo()
        #expect(try bench.verdict("a.example") == .stop)
        #expect(try bench.verdict("b.example") == .note)
    }

    /// A caller that stores a change worked out before another one was taken is told, not thanked.
    @Test func `a change worked out before another was taken is refused, and says so`() throws {
        var bench = try Self.bench()
        let ids = bench.queue.items.map(\.id)
        let stop = try bench.change(.stop, for: [ids[0]])
        let add = try bench.change(.addToScope, for: [ids[1]])
        bench.policy = stop.policy
        try bench.queue.accept(stop)
        #expect(!add.isCurrent(for: bench.policy))
        let before = bench.queue
        #expect(throws: ReviewRefusal.outOfDate) { try bench.queue.accept(add) }
        #expect(bench.queue == before)
        #expect(bench.queue.items.map(\.id) == [ids[1]])
    }

    /// The second click finds nothing left to decide, and the first stands.
    @Test func `of two quick actions on one item the first is the one that counts`() throws {
        var bench = try Self.bench()
        let id = bench.queue.items[0].id
        let stop = try bench.propose(.stop, for: [id])
        let add = try bench.propose(.addToScope, for: [id])
        try bench.store(stop)
        let after = bench
        #expect(throws: ReviewRefusal.notOffered) { try bench.store(add) }
        #expect(bench.queue == after.queue)
        #expect(bench.policy == after.policy)
        #expect(try bench.verdict("a.example") == .stop)
    }

    /// The person writes a rule for the place between the click and the store.
    @Test func `a rule written meanwhile refuses the action it overrules`() throws {
        var bench = try Self.bench()
        let ids = bench.queue.items.map(\.id)
        let proposal = try bench.propose(.stop)
        let rule = ReviewOfferTests.rule(.pass)
        bench.policy.rules = [rule]
        let left = try bench.store(proposal)
        #expect(left.map(\.item.id) == [ids[1]])
        #expect(bench.queue.items.map(\.id) == [ids[0]])
    }

    // MARK: The grants Stop ends

    /// Half an hour from now for the example session.
    static func grant(_ id: Int, _ destination: Grant.Destination, _ bench: ReviewBench) throws -> Grant {
        let now = bench.flows.clock.now.wall
        return try Grant(
            id: GrantID(rawValue: Fixture.id(id)), subject: .session(root: Holder.root()), destination: destination,
            kind: .untilTime, issued: now, expires: now.adding(microseconds: 1_800_000_000)
        )
    }

    @Test func `stop names the live grants it ends, before and after it is chosen`() throws {
        var bench = try Self.bench()
        try bench.take(.allowForOneHour, for: [bench.queue.items[0].id])
        try bench.note("a.example")
        let hour = try #require(bench.policy.grants.first)
        bench.flows.clock.advance(seconds: 1)
        let session = try Self.grant(7, .address(Fixture.documentationAddress), bench)
        let elsewhere = try Self.grant(8, .host(Fixture.domain("c.example")), bench)
        bench.policy.grants += [session, elsewhere]
        let lines = bench.cards[0].lines
        // The address served both hosts, so stopping either ends its grant. The hour is for one of them.
        #expect(Set(lines.map(\.endedByStop)) == [[hour, session], [session]])
        let change = try bench.change(.stop)
        #expect(Set(change.ends) == [hour, session])
        #expect(change.ends.count == 2)
        #expect(change.policy.grants == [elsewhere])
        #expect(hour.subject == .actor(Fixture.agentActor))
        for action in ReviewOfferTests.permits {
            #expect(try bench.change(action).ends.isEmpty)
        }
        // One that ran out ends too, and there is nothing to say of it.
        bench.flows.clock.advance(seconds: 3600)
        #expect(bench.cards[0].lines.map(\.endedByStop) == [[], []])
        #expect(try bench.change(.stop).ends.isEmpty)
    }
}
