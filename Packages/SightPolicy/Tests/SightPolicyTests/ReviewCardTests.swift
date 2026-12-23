// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// How the queue is grouped for the person: a card for each actor, a line for each destination (policy-engine §9, B14).
@Suite("Review cards")
struct ReviewCardTests {
    static func service(_ key: String) throws -> AnswerTarget {
        try .service(ServiceKey(key))
    }

    @Test func `an agent's items are one card, with a line for each service and project`() throws {
        var bench = try ReviewBench.withServices()
        let elsewhere = ProjectID(rawValue: Fixture.id(0xB1))
        bench.projects = [Holder.root(2): .known(elsewhere)]
        try bench.note("packages.example")
        try bench.note("packages-files.example", by: Holder.session(1))
        try bench.note("code.example")
        try bench.note("packages.example", by: Holder.session(2, project: .known(elsewhere)))
        try bench.note("unlisted.example", by: Holder.session(3, agent: Fixture.otherAgent))
        let cards = bench.cards
        #expect(cards.count == 2)
        let agent = try #require(cards.first { $0.actor == Fixture.agentActor })
        #expect(agent.lines.count == 3)
        let packages = try agent.lines.filter { try $0.destination == Self.service("example-packages") }
        #expect(Set(packages.map(\.project)) == [Fixture.project, elsewhere])
        let first = try #require(packages.first { $0.project == Fixture.project })
        #expect(first.items.count == 2)
        #expect(first.flows == 2)
        let other = try #require(cards.first { $0.actor == Fixture.otherAgentActor })
        #expect(other.lines.map(\.destination) == [.host(Fixture.domain("unlisted.example").host, address: nil)])
        // Every item is on exactly one line.
        #expect(Set(cards.flatMap(\.lines).flatMap(\.items)) == Set(bench.queue.items.map(\.id)))
        #expect(cards.flatMap(\.lines).flatMap(\.items).count == bench.queue.items.count)
    }

    /// A service is named only where an entry for it would cover the host: on a domain of its own, by a bound name.
    @Test func `a shared domain, a claimed name and an address are never shown as the service`() throws {
        var bench = try ReviewBench.withServices()
        try bench.note("packages-pages.example")
        try bench.see(bench.flows.flow(to: Fixture.destination([Fixture.name("code.example", .tlsClientHello)])))
        let loopback = Address.v4("127.0.0.1")
        try bench.see(bench.flows.flow(to: Fixture.destination(
            [Fixture.name("code.example")], address: loopback, port: 5432
        )))
        try bench.see(bench.flows.flow(to: Fixture.named("printer")))
        try bench.see(bench.flows.flow(to: Fixture.destination(address: nil)))
        let shown = Set(bench.cards.flatMap(\.lines).map(\.destination))
        let printer = try #require(HostName(ObservedString("printer")))
        #expect(shown == [
            .host(Fixture.domain("packages-pages.example").host, address: nil),
            .address(Fixture.documentationAddress),
            .thisMac(loopback, port: 5432),
            .host(printer, address: Fixture.documentationAddress),
            .notKnown,
        ])
    }

    @Test func `the newest line comes first, and a repeat moves none`() throws {
        var bench = ReviewBench()
        for host in ["a.example", "b.example"] {
            try bench.note(host)
            bench.flows.clock.advance(seconds: 1)
        }
        try bench.note("c.example", by: .app(signature: Holder.app))
        func shown() -> [[AnswerTarget?]] {
            bench.cards.map { $0.lines.map(\.destination) }
        }
        func host(_ text: String) -> AnswerTarget {
            .host(Fixture.domain(text).host, address: nil)
        }
        let expected = [[host("c.example")], [host("b.example"), host("a.example")]]
        #expect(shown() == expected)
        bench.flows.clock.advance(seconds: 1)
        try bench.note("a.example")
        #expect(shown() == expected)
    }

    @Test func `programs the policy cannot name have a card each`() throws {
        var bench = ReviewBench()
        try bench.see(bench.flows.flow(.program, process: .known(Holder.process(1))))
        try bench.see(bench.flows.flow(.program, process: .known(Holder.process(2))))
        try bench.see(bench.flows.flow(.program, process: .unknown(.notReported)))
        try bench.see(bench.flows.flow(Holder.signedApp))
        let cards = bench.cards
        #expect(cards.count == 4)
        #expect(cards.count(where: { $0.actor == nil }) == 3)
    }

    /// The words on a control say where it reaches: an entry can cover a whole service, a grant never does.
    @Test func `a line says where each action reaches, and an action changes the policy there`() throws {
        // Under Coding agent, the registry's preset, the agent could reach any package registry already.
        var bench = try ReviewBench.withServices(scopes: [ReviewActionTests.scope()])
        try bench.note("packages.example")
        try bench.note("packages-files.example")
        try bench.note("packages.example", by: Holder.session(1))
        let line = try #require(bench.cards.first?.lines.first)
        let hosts = ["packages.example", "packages-files.example"].map { Fixture.domain($0) }
        #expect(line.items.count == 3)
        for action in [ReviewAction.addToScope, .stop] {
            #expect(try line.reach(of: action) == [Self.service("example-packages")])
            let scope = try #require(bench.change(action).policy.scopes.last)
            #expect(scope.entries(action == .stop ? .never : .mayReach) == [ReviewActionTests.service])
        }
        for action in [ReviewAction.allowForSession, .allowForOneHour] {
            #expect(line.reach(of: action) == hosts.map { .host($0.host, address: nil) })
            #expect(try Set(bench.change(action).policy.grants.map(\.destination)) == Set(hosts.map { .host($0) }))
        }
        bench.live = [Holder.root(1)]
        let later = try #require(bench.cards.first?.lines.first)
        #expect(later.reach(of: .allowForSession) == [.host(hosts[0].host, address: nil)])
        bench.live = []
        let last = try #require(bench.cards.first?.lines.first)
        #expect(last.reach(of: .allowForSession).isEmpty)
    }

    /// An entry is for one direction, so one line for both would say more than its action does.
    @Test func `what came in and what went out are two lines`() throws {
        var bench = ReviewBench()
        for direction in [Direction.outbound, .inbound] {
            try bench.see(bench.flows.flow(to: Fixture.destination(direction: .known(direction))))
            bench.flows.clock.advance(seconds: 1)
        }
        let lines = bench.cards.flatMap(\.lines)
        #expect(lines.map(\.destination) == Array(repeating: .address(Fixture.documentationAddress), count: 2))
        #expect(lines.map(\.direction) == [.known(.inbound), .known(.outbound)])
        // A grant lets through only what goes out.
        #expect(lines.map(\.offers) == [[.addToScope, .stop], ReviewAction.allCases])
    }

    @Test func `a card offers what any of its lines does`() throws {
        // Held by the person's own rule, which is read before any scope.
        let rule = Rule(
            id: TableFixture.ruleID(1), subject: .actor(Fixture.agentActor),
            destination: ScopeEntry(.host(Fixture.domain("b.example"))), verdict: .hold
        )
        var bench = ReviewBench(rules: [rule])
        try bench.note("a.example")
        bench.flows.clock.advance(seconds: 1)
        let ruled = try bench.flows.wait(
            bench.flows.flow(to: Fixture.named("b.example"), reason: .rule, rule: rule.id)
        )
        bench.end(bench.flows.answer(ruled, .allowOnce).ends)
        let card = try #require(bench.cards.first)
        #expect(card.lines.map(\.offers) == [[.allowForSession, .allowForOneHour], ReviewAction.allCases])
        #expect(card.lines.first?.overruler(of: .stop) == .rule(rule.id))
        #expect(card.lines.last?.overruler(of: .stop) == nil)
        #expect(card.offers == ReviewAction.allCases)
        // With the session over, nothing can be allowed for it.
        bench.live = []
        #expect(bench.cards.first?.offers == [.addToScope, .allowForOneHour, .stop])
    }
}
