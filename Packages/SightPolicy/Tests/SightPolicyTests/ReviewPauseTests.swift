// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// A pause overrules no action and outlasts it, so the line and the change say that it holds (policy-engine §9).
@Suite("Review and pauses")
struct ReviewPauseTests {
    /// Who is paused, and what a line about one actor says of it.
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var actor: FlowActor = Holder.session()
        var paused: [ActorRef] = []
        var allAgents = false
        let expected: [ReviewPause]
    }

    static let agent = Fixture.agentActor
    static let outer = Fixture.otherAgentActor
    static let app = ActorRef.app(signature: Holder.app)

    static let cases: [Case] = [
        Case(testDescription: "nobody", expected: []),
        Case(testDescription: "the agent", paused: [agent], expected: [.actor(agent)]),
        Case(testDescription: "the agent around it", paused: [outer], expected: [.actor(outer)]),
        Case(testDescription: "both", paused: [outer, agent], expected: [.actor(agent), .actor(outer)]),
        Case(testDescription: "all agents", allAgents: true, expected: [.allAgents]),
        Case(
            testDescription: "all agents, and the agent by itself",
            paused: [agent], allAgents: true, expected: [.allAgents, .actor(agent)]
        ),
        Case(testDescription: "an app, for the agent", paused: [app], expected: []),
        Case(testDescription: "an app, for itself", actor: Holder.signedApp, paused: [app], expected: [.actor(app)]),
        Case(testDescription: "all agents, for an app", actor: Holder.signedApp, allAgents: true, expected: []),
        Case(testDescription: "all agents, for a program", actor: .program, allAgents: true, expected: []),
    ]

    /// In Watch, with no rule, nothing but a pause stops a flow, so the table says whether there is one.
    @Test(arguments: cases)
    func `a line names the pauses that stop its flows`(_ item: Case) throws {
        var bench = ReviewOfferTests.nested()
        bench.policy.mode = .watch
        try bench.note("a.example", by: item.actor)
        bench.policy.paused = Policy.Paused(actors: item.paused, allAgents: item.allAgents)
        #expect(bench.cards[0].lines[0].pauses == item.expected)
        let verdict = try bench.verdict(bench.policy, bench.queue.items[0])
        #expect(verdict == (item.expected.isEmpty ? .pass : .stop))
    }

    @Test func `a line of several sessions names each pause once`() throws {
        var bench = ReviewOfferTests.nested()
        // The first was started inside the other agent's session, and the second was not.
        for session in [Holder.session(), Holder.session(1)] {
            try bench.note("a.example", by: session)
        }
        #expect(bench.cards[0].lines.map(\.items.count) == [2])
        bench.policy.paused.actors = [Self.agent, Self.outer]
        #expect(bench.cards[0].lines[0].pauses == [.actor(Self.agent), .actor(Self.outer)])
    }

    /// A pause says nothing of the place, and ends when the person lifts it.
    @Test(arguments: ReviewAction.allCases)
    func `an action is taken while the agent is paused, and the change says that it still is`(
        _ action: ReviewAction
    ) throws {
        var bench = ReviewBench()
        try bench.note("a.example")
        bench.policy.paused.allAgents = true
        #expect(bench.offers == [ReviewAction.allCases])
        #expect(try bench.change(action).pauses == [.allAgents])
        try bench.take(action)
        #expect(bench.queue.items.isEmpty)
        #expect(try bench.verdict("a.example") == .stop)
        bench.policy.paused = .none
        #expect(try bench.verdict("a.example") == (action == .stop ? .stop : .pass))
    }

    @Test func `the change names no pause of an item it leaves waiting`() throws {
        var bench = ReviewBench(rules: [ReviewOfferTests.rule(.pass, .everyone)])
        for (host, actor) in [("a.example", Holder.session()), ("b.example", Holder.signedApp)] {
            try bench.note(host, by: actor)
        }
        bench.policy.paused.actors = [Self.agent]
        let change = try bench.change(.stop)
        #expect(change.items == [bench.queue.items[1].id])
        #expect(change.pauses.isEmpty)
    }
}
