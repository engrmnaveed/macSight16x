// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What each choice does, to the flows, to the policy and to the other holds (policy-engine §6).
@Suite("Hold queue: answers")
struct HoldQueueAnswerTests {
    static let empty = Policy(
        generation: 7, mode: .guard, scopes: [], rules: [], grants: [], paused: .none, settings: .standard
    )

    @Test func `keep stopped drops every hold on the prompt and changes no policy`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(Holder.session(1)))
        let elsewhere = try bench.wait(bench.flow(to: Fixture.named("other.example")))
        let otherSession = try bench.wait(bench.flow(Holder.session(2)))
        #expect(bench.change(.keepStopped) == nil)
        let reply = bench.answer(named, .keepStopped)
        #expect(reply.result == .taken)
        #expect(reply.ends.map(\.hold) == [named, otherSession])
        #expect(reply.ends.allSatisfy { $0.ending == .keptStopped && $0.ending.verdict == .stop })
        #expect(bench.queue.prompt?.hold == elsewhere)
    }

    @Test func `allow once passes the flows of its hold and changes nothing else`() throws {
        var bench = HoldBench()
        let flows = [bench.flow(Holder.session(1)), bench.flow(Holder.session(1))]
        let named = try bench.wait(flows[0])
        #expect(try bench.wait(flows[1]) == named)
        let otherSession = try bench.wait(bench.flow(Holder.session(2)))
        #expect(bench.change(.allowOnce) == nil)
        let reply = bench.answer(named, .allowOnce(flows.map(\.flow)))
        #expect(reply.ends.map(\.flows) == [flows.map(\.flow)])
        #expect(reply.ends.map(\.ending) == [.allowedOnce])
        #expect(reply.left.isEmpty)
        #expect(bench.queue.prompt?.hold == otherSession)
        // The next one is held again.
        #expect(try bench.wait(bench.flow(Holder.session(1))) != named)
    }

    @Test func `allow for this session gives one grant, for that session and destination alone`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(Holder.session(1)))
        let otherSession = try bench.wait(bench.flow(Holder.session(2)))
        let grant = try bench.grant()
        #expect(try grant == Grant.forSession(
            id: grant.id,
            root: Holder.root(1),
            destination: .host(Fixture.domain("drop.example")),
            issued: bench.clock.now.wall
        ))
        var expected = Self.empty
        expected.grants = [grant]
        expected.generation = 8
        #expect(Self.empty.applying(.grant(grant)) == expected)
        let reply = bench.answer(named, .allowForSession(grant))
        #expect(reply.ends.map(\.hold) == [named])
        #expect(reply.ends.map(\.ending) == [.allowedForSession(grant.id)])
        #expect(bench.queue.prompt?.hold == otherSession)
    }

    @Test(arguments: [HoldChoice.allowForSession, .addToScope])
    func `a lasting answer also ends that session's other hold for the destination`(_ choice: HoldChoice) throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow())
        for _ in 1 ..< 32 {
            bench.hold(bench.flow())
        }
        let overflow = try bench.wait(bench.flow())
        #expect(overflow != named)
        let grant = try bench.grant()
        let reply = bench.answer(named, choice == .addToScope ? .addToScope : .allowForSession(grant))
        #expect(reply.ends.map(\.hold) == [named, overflow])
    }

    @Test func `add to scope puts one May reach entry in the scope of the actor and project`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow())
        let addition = try bench.addition()
        #expect(addition.owner == Fixture.agentActor)
        #expect(addition.project == Fixture.project)
        #expect(addition.list == .mayReach)
        #expect(addition.entry == ScopeEntry(.host(Fixture.domain("drop.example"))))
        #expect(bench.answer(named, .addToScope).ends.map(\.ending) == [.addedToScope])
    }

    @Test func `add to scope names this Mac by address and port, whatever the host is called`() throws {
        var bench = HoldBench()
        let loopback = Address.v4("127.0.0.1")
        let named = Fixture.destination([Fixture.name("db.example")], address: loopback, port: 5432)
        bench.hold(bench.flow(to: named))
        #expect(try bench.addition().entry == ScopeEntry(.address(loopback), ports: PortRange(5432)))
    }

    /// A choice for the score is no choice for what the person's rule or Always ask holds, on the same prompt.
    @Test(arguments: [HoldChoice.allowOnce, .addToScope], [ReasonCode.rule, .alwaysAsk, .outerSession])
    func `a flow held for another kind of reason waits on where the answer is not for it`(
        _ choice: HoldChoice,
        other: ReasonCode
    ) throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(to: Places.host("drop.example", port: 443)))
        let ssh = try bench.wait(bench.flow(to: Places.host("drop.example", port: 22), reason: other))
        #expect(try bench.choose(choice).ends.map(\.hold) == [named])
        #expect(bench.queue.prompt?.hold == ssh)
        #expect(bench.queue.prompt?.first.reason == other)
        #expect(bench.queue.prompt?.ports == [22])
    }

    /// A live grant answers every hold, so it answers these too.
    @Test func `allow for this session ends that session's holds for the destination, whatever held them`() throws {
        var bench = HoldBench()
        let holds = try [ReasonCode.scored, .rule, .alwaysAsk, .outerSession].map {
            try bench.wait(bench.flow(reason: $0))
        }
        #expect(Set(holds).count == 4)
        let reply = try bench.answer(holds[0], .allowForSession(bench.grant()))
        #expect(reply.ends.map(\.hold) == holds)
        #expect(bench.queue.prompt == nil)
    }

    @Test func `a claimed name is never what an answer covers`() throws {
        var bench = HoldBench()
        let claimed = Fixture.destination([
            Fixture.name("model.example", .tlsClientHello), Fixture.name("model.example", .dnsAnswer),
        ])
        bench.hold(bench.flow(to: claimed))
        #expect(try bench.grant().destination == .address(Fixture.documentationAddress))
        #expect(try bench.addition().entry == ScopeEntry(.address(Fixture.documentationAddress)))
    }

    // MARK: A pause

    /// A holder, and whether a pause of the example agent, of every agent and bot, or of the app covers it.
    struct Paused: Sendable {
        let actor: FlowActor
        var byAgent = false
        var byAll = false
        var byApp = false
    }

    static let holders = [
        Paused(actor: Holder.session(1), byAgent: true, byAll: true),
        Paused(actor: Holder.session(2, agent: Fixture.otherAgent, kind: .bot), byAll: true),
        Paused(
            actor: Holder.session(
                3,
                agent: Fixture.otherAgent,
                inside: SessionChain(sessions: [Holder.root(9)], leftOut: 0, isComplete: true)
            ),
            byAgent: true,
            byAll: true
        ),
        // It may be inside the paused agent's session, which is the stricter reading.
        Paused(
            actor: Holder.session(
                4,
                agent: Fixture.otherAgent,
                inside: SessionChain(sessions: [], leftOut: 0, isComplete: false)
            ),
            byAgent: true,
            byAll: true
        ),
        Paused(
            actor: Holder.session(
                5,
                agent: Fixture.otherAgent,
                inside: SessionChain(
                    sessions: [Holder.root(8, agent: Fixture.otherAgent)],
                    leftOut: 1,
                    isComplete: true
                )
            ),
            byAgent: true,
            byAll: true
        ),
        Paused(actor: .app(signature: Holder.app), byApp: true),
        Paused(actor: .possibleAgent(signature: Holder.app), byApp: true),
        Paused(actor: .system(strength: .incomplete)),
        Paused(actor: .program),
    ]

    @Test func `a pause stops the holds it covers and no other`() throws {
        var bench = HoldBench()
        let holds = try Self.holders.map { try bench.wait(bench.flow($0.actor)) }
        func paused(_ actor: ActorRef?) -> [HoldID] {
            var queue = bench.queue
            let ends = queue.pause(actor, at: bench.clock.now)
            #expect(ends.allSatisfy { $0.ending == .stoppedByPause && $0.ending.verdict == .stop })
            return ends.map(\.hold)
        }
        #expect(paused(Fixture.agentActor) == zip(holds, Self.holders).filter(\.1.byAgent).map(\.0))
        #expect(paused(nil) == zip(holds, Self.holders).filter(\.1.byAll).map(\.0))
        #expect(paused(.app(signature: Holder.app)) == zip(holds, Self.holders).filter(\.1.byApp).map(\.0))
        #expect(paused(.system) == [holds[7]])
    }
}
