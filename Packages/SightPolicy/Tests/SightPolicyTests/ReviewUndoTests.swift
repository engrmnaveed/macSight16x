// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Undo gives back exactly the policy before the action, and the items, until the queue view is left
/// (policy-engine §9).
@Suite("Review undo")
struct ReviewUndoTests {
    /// A policy with something in every list, so that a change in the wrong place would show.
    static func bench() throws -> ReviewBench {
        var bench = try ReviewBench.withServices(scopes: [
            Preset.assistantBot.scope(
                id: ScopeID(rawValue: Fixture.id(1)), owner: Fixture.agentActor, project: nil
            ),
            Preset.modelOnly.scope(
                id: ScopeID(rawValue: Fixture.id(2)), owner: Fixture.otherAgentActor, project: Fixture.project
            ),
        ])
        let now = bench.flows.clock.now.wall
        // Stopping these ends all but the first, two of them at once, and none stands at the front.
        let hosts = ["b.example", "packages.example", "a.example", "packages-files.example"]
        for (index, host) in hosts.enumerated() {
            try bench.policy.grants.append(.forSession(
                id: GrantID(rawValue: Fixture.id(10 + index)),
                root: Holder.root(),
                destination: .host(Fixture.domain(host)),
                issued: now
            ))
        }
        for host in ["packages.example", "a.example"] {
            try bench.note(host)
            try bench.note(host, by: Holder.session(1, agent: Fixture.otherAgent))
        }
        bench.live.insert(Holder.root(1, agent: Fixture.otherAgent))
        return bench
    }

    @Test(arguments: ReviewAction.allCases)
    func `undo restores exactly the policy before and the items`(_ action: ReviewAction) throws {
        var bench = try Self.bench()
        let before = bench.policy
        let waiting = bench.queue.items
        try bench.take(action)
        #expect(bench.policy.content != before.content)
        #expect(bench.queue.items.isEmpty)
        #expect(bench.queue.lastDecided.map(\.outcome) == Array(repeating: .decided(action), count: 4))
        try bench.undo()
        #expect(bench.policy.content == before.content)
        #expect(bench.queue.items == waiting)
        // The restored policy is a later version, so its number goes on rising.
        #expect(bench.policy.generation == before.generation + 2)
        #expect(!bench.canUndo)
    }

    @Test func `several actions are undone newest first`() throws {
        var bench = try Self.bench()
        var policies = [bench.policy.content]
        let items = bench.queue.items.map(\.id)
        for (item, action) in zip(items, ReviewAction.allCases) {
            try bench.take(action, for: [item])
            policies.append(bench.policy.content)
        }
        #expect(Set(policies).count == 5)
        for expected in policies.dropLast().reversed() {
            try bench.undo()
            #expect(bench.policy.content == expected)
        }
        #expect(!bench.canUndo)
        #expect(bench.queue.items.map(\.id) == items)
    }

    @Test func `there is no undo once the view is left`() throws {
        var bench = try Self.bench()
        try bench.take(.addToScope)
        let after = bench.policy
        bench.queue.leaveView()
        #expect(bench.queue.lastDecided.isEmpty)
        #expect(!bench.canUndo)
        #expect(bench.policy == after)
    }

    /// The policy is checked and saved between the two calls, and the person may leave the view then.
    @Test func `an action saved after the view was left cannot be undone`() throws {
        var bench = try Self.bench()
        let change = try bench.change(.stop)
        bench.queue.leaveView()
        let decided = try bench.queue.accept(change)
        #expect(decided.count == 4)
        #expect(!bench.canUndo)
    }

    @Test func `an undo saved after the view was left still brings its items back`() throws {
        var bench = try Self.bench()
        let waiting = bench.queue.items
        try bench.take(.stop)
        let proposal = try #require(bench.queue.proposeUndo(bench.context))
        let change = try bench.queue.change(bench.policy, by: proposal)
        bench.queue.leaveView()
        try bench.queue.accept(change)
        #expect(bench.queue.items == waiting)
        // One not worked out by then is over: what the person decided stands.
        #expect(throws: ReviewRefusal.outOfDate) { try bench.queue.change(bench.policy, by: proposal) }
    }

    @Test(arguments: ReviewAction.allCases)
    func `undo keeps what else changed meanwhile`(_ action: ReviewAction) throws {
        var bench = try Self.bench()
        var expected = bench.policy
        try bench.take(action)
        let grant = try Grant.forSession(
            id: GrantID(rawValue: Fixture.id(20)),
            root: Holder.root(2),
            destination: .host(Fixture.domain("later.example")),
            issued: bench.flows.clock.now.wall
        )
        bench.policy.paused.allAgents = true
        bench.policy = bench.policy.applying(.grant(grant))
        expected.paused.allAgents = true
        expected.grants.append(grant)
        try bench.undo()
        #expect(bench.policy.content == expected.content)
    }

    /// The scope the action made has the person's own later entry in it, so it is not thrown away.
    @Test func `undo keeps a scope the person has since changed, without the action's entry`() throws {
        var bench = try Self.bench()
        let items = bench.queue.items.filter { $0.record.actor == Holder.session() }.map(\.id)
        try bench.take(.addToScope, for: items)
        let made = try #require(bench.policy.scopes.last)
        #expect(made.project == Fixture.project)
        let later = ScopeEntry(.host(Fixture.domain("later.example")))
        bench.policy.scopes[bench.policy.scopes.count - 1].mayReach.append(later)
        try bench.undo()
        #expect(bench.policy.scopes.last?.id == made.id)
        #expect(bench.policy.scopes.last?.mayReach == bench.policy.scopes[0].mayReach + [later])
    }

    @Test func `undo does not bring back a grant for a session that has ended`() throws {
        var bench = try Self.bench()
        let ended = bench.policy.grants.filter { $0.destination == .host(Fixture.domain("a.example")) }
        #expect(ended.count == 1)
        try bench.take(.stop)
        bench.live.remove(Holder.root())
        try bench.undo()
        #expect(bench.policy.grants.map(\.destination) == [.host(Fixture.domain("b.example"))])
    }

    /// A policy at its share of the table's string pool has no room for one name more, and every action adds one.
    @Test(arguments: ReviewAction.allCases)
    func `a refused action changes nothing: the items wait and there is nothing to undo`(
        _ action: ReviewAction
    ) throws {
        var bench = ReviewBench()
        bench.policy = PolicyLimit.policy(.longestNames, costing: TablePoolBudget.policyBytes)
        try bench.note("a.example")
        let before = bench
        let cost = TablePoolBudget.policyBytes + "a.example".utf8.count + 2
        #expect(throws: CompileRefusal.policyTooCostlyForTable(bytes: cost)) { try bench.take(action) }
        #expect(bench.queue == before.queue)
        #expect(bench.policy == before.policy)
        #expect(!bench.canUndo)
    }

    /// The grants an undo gives back need room that something else may have taken since.
    @Test func `a refused undo changes nothing, and can be made later`() throws {
        var bench = try ReviewBench.withServices(scopes: [ReviewActionTests.scope()])
        try bench.note("packages.example")
        try bench.note("packages-files.example")
        try bench.take(.allowForSession)
        try bench.note("packages.example")
        try bench.take(.stop)
        let owner = Fixture.otherAgent.rawValue.utf8.count + 2
        let room = TablePoolBudget.policyBytes - bench.policy.tablePoolBytes - owner
        let names = PolicyLimit.names(costing: room, length: HostName.maximumBytes)
        bench.policy.scopes.append(CompileCase.scope(
            0x91, owner: Fixture.otherAgentActor, never: names.map { ScopeEntry(.host($0)) }
        ))
        #expect(bench.policy.tablePoolBytes == TablePoolBudget.policyBytes)
        let before = bench
        #expect(throws: CompileRefusal.self) { try bench.undo() }
        #expect(bench.queue == before.queue)
        #expect(bench.policy == before.policy)
        bench.policy.scopes.removeLast()
        try bench.undo()
        #expect(bench.policy.grants.count == 2)
        #expect(bench.queue.items.count == 1)
    }

    @Test func `a flow seen after the action joins its item when that comes back`() throws {
        var bench = try Self.bench()
        let item = try #require(bench.queue.items.first)
        try bench.take(.allowForOneHour)
        bench.flows.clock.advance(seconds: 5)
        try bench.note("packages.example")
        #expect(bench.queue.items.count == 1)
        try bench.undo()
        #expect(bench.queue.items.count == 4)
        let back = try #require(bench.queue.items.first { $0.id == item.id })
        #expect(back.flows == 2)
        #expect(back.firstSeen == item.firstSeen)
        #expect(back.lastSeen == bench.flows.clock.now.wall)
    }

    @Test func `an undo is not taken twice, and says so`() throws {
        var bench = try Self.bench()
        try bench.take(.addToScope)
        try bench.note("later.example")
        try bench.take(.stop)
        let proposal = try #require(bench.queue.proposeUndo(bench.context))
        let change = try bench.queue.change(bench.policy, by: proposal)
        try bench.queue.accept(change)
        let once = bench.queue
        #expect(throws: ReviewRefusal.outOfDate) { try bench.queue.accept(change) }
        // Nor does it undo the action before, which is the last one now.
        #expect(throws: ReviewRefusal.outOfDate) { try bench.store(proposal) }
        #expect(bench.queue == once)
    }

    @Test func `items that expire while an action is checked do not come back as decided`() throws {
        var bench = try Self.bench()
        let proposal = try bench.propose(.stop)
        let change = try bench.queue.change(bench.policy, by: proposal)
        bench.flows.clock.advance(microseconds: 7 * ReviewBench.day)
        let expired = bench.queue.expire(at: bench.flows.clock.now.wall)
        #expect(expired.count == 4)
        #expect(throws: ReviewRefusal.notOffered) { try bench.queue.change(bench.policy, by: proposal) }
        let decided = try bench.queue.accept(change)
        #expect(decided.isEmpty)
        // The policy did change, so it can still be undone.
        #expect(bench.canUndo)
    }

    @Test func `at most 100 actions can be undone`() throws {
        var bench = ReviewBench()
        for index in 0 ... ReviewUndo.mostActions {
            try bench.note("h\(index).example")
            try bench.take(.stop)
        }
        #expect(ReviewUndo.mostActions == 100)
        var undone = 0
        while bench.canUndo {
            try bench.undo()
            undone += 1
        }
        #expect(undone == 100)
        #expect(bench.policy.scopes.map(\.never.count) == [1])
    }

    /// Whoever stores the items knows them by their identifiers, so one that goes must be named.
    @Test func `an item taken into one that comes back is given to the caller`() throws {
        var bench = try Self.bench()
        let back = try #require(bench.queue.items.first)
        try bench.take(.stop)
        bench.flows.clock.advance(seconds: 5)
        try bench.note("packages.example")
        let since = try #require(bench.queue.items.first)
        let left = try bench.undo()
        #expect(left == [ReviewedItem(item: since, outcome: .joined(back.id))])
        #expect(bench.queue.items.contains { $0.id == back.id })
        #expect(!bench.queue.items.contains { $0.id == since.id })
    }
}
