// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which choices a hold offers, and the answers the queue refuses: one not offered, a late one, a second one and a
/// grant for something else (policy-engine §6).
@Suite("Hold queue: refused answers")
struct HoldQueueRefusalTests {
    /// A held flow and the choices its prompt offers.
    struct Offer: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let actor: FlowActor
        let destination: FlowDestination
        let reason: ReasonCode
        let choices: [HoldChoice]

        init(
            _ description: String,
            by actor: FlowActor = Holder.session(),
            to destination: FlowDestination = Fixture.named("drop.example"),
            for reason: ReasonCode = .scored,
            offers choices: [HoldChoice]
        ) {
            testDescription = description
            self.actor = actor
            self.destination = destination
            self.reason = reason
            self.choices = choices
        }
    }

    static let named = [Fixture.name("drop.example")]
    static let app = FlowActor.app(signature: Holder.app)
    static let every = HoldChoice.allCases
    static let withoutScope: [HoldChoice] = [.keepStopped, .allowOnce, .allowForSession]
    static let withoutSession: [HoldChoice] = [.keepStopped, .allowOnce, .addToScope]
    static let neither: [HoldChoice] = [.keepStopped, .allowOnce]

    static let offers: [Offer] = [
        Offer("the score", offers: every),
        Offer("on something new", for: .onNewFloor, offers: every),
        Offer("new under anywhere", for: .inScopeNew, offers: every),
        Offer("no scope", for: .noScope, offers: every),
        Offer("an address", to: Fixture.at(Address.v4("192.0.2.1")), offers: every),
        // Rules and Always ask come before May reach, so an entry there would change nothing. A grant answers both.
        Offer("a rule", for: .rule, offers: withoutScope),
        Offer("Always ask", for: .alwaysAsk, offers: withoutScope),
        Offer("an enclosing session", for: .outerSession, offers: withoutScope),
        // A grant lets through outbound flows only, and needs a session.
        Offer("inbound", to: Fixture.destination(named, direction: .known(.inbound)), offers: withoutSession),
        Offer("a side not known", to: Fixture.destination(named, direction: .unknown(.notReported)), offers: neither),
        Offer("an app with a scope", by: app, offers: withoutSession),
        Offer("an app and a rule", by: app, for: .rule, offers: neither),
        Offer("an unsigned program", by: .program, for: .rule, offers: neither),
        // With no address, an entry or a grant for the bound name still lets the flow through; with no name either,
        // there is nothing to name.
        Offer(
            "a name and no address",
            to: Fixture.destination(named, address: nil),
            for: .destinationNotKnown,
            offers: every
        ),
        Offer("no name and no address", to: Places.nowhere, for: .destinationNotKnown, offers: neither),
        // A grant names no port, so one here would let through every other service on this Mac. An entry has the port.
        Offer("a port of this Mac", to: Places.database, offers: withoutSession),
        Offer("a port of this Mac and a rule", to: Places.database, for: .rule, offers: neither),
        Offer(
            "a named port of this Mac",
            to: Fixture.destination(named, address: Address.v4("127.0.0.1"), port: 5432),
            offers: withoutSession
        ),
        // The policy could name only the address, and so every other host there.
        Offer("a host the policy cannot name", to: Places.unheld, offers: neither),
        Offer("a host with a single label", to: Fixture.named("printer"), offers: neither),
        // Nor is the domain above it offered: it covers every other host there too.
        Offer("a host of 17 labels", to: Fixture.named(LongNameTests.name(17)), offers: neither),
        Offer("a host of 16 labels", to: Fixture.named(LongNameTests.name(16)), offers: every),
    ]

    @Test(arguments: offers)
    func `the prompt offers what would change the outcome, and the queue refuses the rest`(_ offer: Offer) throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow(offer.actor, to: offer.destination, reason: offer.reason))
        let prompt = try #require(bench.queue.prompt)
        #expect(prompt.choices == offer.choices)
        for choice in HoldChoice.allCases where !offer.choices.contains(choice) {
            #expect(bench.change(choice) == nil)
            let answer = Self.answer(choice, to: hold, on: bench)
            #expect(bench.answer(hold, answer) == HoldReply(result: .choiceNotOffered, ends: []))
        }
        #expect(bench.queue.prompt == prompt)
    }

    /// The answer a choice gives to a hold with every flow that is on it. The grant fits the bench's usual flow.
    static func answer(_ choice: HoldChoice, to hold: HoldID, on bench: HoldBench) -> HoldResolution.Answer {
        switch choice {
        case .keepStopped: .keepStopped
        case .allowOnce: bench.allowOnce(hold)
        case .allowForSession:
            .allowForSession(try! Grant.forSession(
                id: GrantID(rawValue: Fixture.id(1)),
                root: Holder.root(),
                destination: .host(Fixture.domain("drop.example")),
                issued: ManualClock().now.wall
            ))
        case .addToScope: .addToScope
        }
    }

    @Test(arguments: HoldChoice.allCases)
    func `an answer at the deadline or after it changes nothing`(_ choice: HoldChoice) throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        bench.clock.advance(seconds: 30)
        let reply = bench.answer(hold, Self.answer(choice, to: hold, on: bench))
        #expect(reply.result == .notWaiting)
        #expect(reply.ends.map(\.ending) == [.timedOut(.stop)])
        #expect(bench.queue.keptStopCount == 0)
        // The same answer one microsecond earlier is taken.
        var early = HoldBench()
        let other = try early.wait(early.flow())
        early.clock.advance(microseconds: 29_999_999)
        #expect(early.answer(other, Self.answer(choice, to: other, on: early)).result == .taken)
    }

    @Test(arguments: HoldChoice.allCases, HoldChoice.allCases)
    func `a second answer to one hold changes nothing`(_ first: HoldChoice, second: HoldChoice) throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        let next = try bench.wait(bench.flow(to: Fixture.named("other.example")))
        #expect(bench.answer(hold, Self.answer(first, to: hold, on: bench)).result == .taken)
        let before = bench.queue
        let again = Self.answer(second, to: hold, on: bench)
        #expect(bench.answer(hold, again) == HoldReply(result: .notWaiting, ends: []))
        #expect(bench.queue == before)
        #expect(bench.queue.prompt?.hold == next)
    }

    @Test func `an answer to a hold there never was changes nothing`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        #expect(bench.answer(HoldID(rawValue: Fixture.id(1)), bench.allowOnce(hold)).result == .notWaiting)
        #expect(bench.queue.prompt?.hold == hold)
    }

    @Test func `a grant that is not for the hold is refused, and the hold waits on`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        let now = bench.clock.now.wall
        let host = Grant.Destination.host(Fixture.domain("drop.example"))
        let id = GrantID(rawValue: Fixture.id(1))
        let wrong: [Grant] = try [
            .forSession(id: id, root: Holder.root(1), destination: host, issued: now),
            .forSession(id: id, root: Holder.root(agent: Fixture.otherAgent), destination: host, issued: now),
            .forSession(id: id, root: Holder.root(), destination: .host(Fixture.domain("example.com")), issued: now),
            .forSession(
                id: id, root: Holder.root(), destination: .address(Fixture.documentationAddress), issued: now
            ),
            .forSession(id: id, root: Holder.root(), destination: host, issued: now.adding(microseconds: 1)),
            .forSession(
                id: id, root: Holder.root(), destination: host, issued: now.adding(microseconds: -Grant.longest)
            ),
            Grant(
                id: id, subject: .actor(Fixture.agentActor), destination: host, kind: .untilTime, issued: now,
                expires: now.adding(microseconds: 60_000_000)
            ),
        ]
        for grant in wrong {
            #expect(bench.answer(hold, .allowForSession(grant)) == HoldReply(result: .grantDoesNotFit, ends: []))
        }
        #expect(bench.queue.prompt?.hold == hold)
        let right = try bench.grant()
        #expect(bench.answer(hold, .allowForSession(right)).result == .taken)
    }
}
