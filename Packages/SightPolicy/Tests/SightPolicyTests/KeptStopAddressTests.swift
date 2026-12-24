// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// An address the person kept stopped is kept whatever name a program goes there by (policy-engine §6). The address is
/// where the flow goes, and the name is the program's to choose.
@Suite("Kept stops: an address, and the names that lead there")
struct KeptStopAddressTests {
    typealias Case = DecisionCase

    static let session = KeptStopClaimTests.session
    static let address = Fixture.at(Fixture.documentationAddress)
    static let neighbor = Fixture.named("neighbor.example")
    static let evaluator = Case.evaluator(Case.policy(scopes: [Case.scope(onNew: .note)]))

    /// The answers that name the address: to a flow with no name, and to one whose server name is not its own.
    static let named = [address, KeptStopClaimTests.claiming()]

    /// Names that lead to the address, as a program may give them.
    static let leading: [(String, FlowDestination)] = [
        ("a name of its own", neighbor),
        ("the same as its server name", Fixture.destination([
            Fixture.name("neighbor.example"), Fixture.name("neighbor.example", .tlsClientHello),
        ])),
        ("another server name", Fixture.destination([
            Fixture.name("neighbor.example"), Fixture.name("other.example", .tlsClientHello),
        ])),
        ("a name the policy cannot hold", Places.unheld),
        ("at another port", Places.host("neighbor.example", port: 22)),
        ("the address as IPv6 writes an IPv4 one", Fixture.destination(
            [Fixture.name("neighbor.example")], address: Address.any("::ffff:192.0.2.10")
        )),
    ]

    @Test(arguments: leading.indices, [session, SignalCase.app])
    func `no name of its own takes a flow to an address kept stopped`(_ index: Int, _ actor: FlowActor) throws {
        let (what, retry) = Self.leading[index]
        for first in Self.named {
            var bench = KeptStopBench(Self.evaluator)
            #expect(bench.fate(of: retry, from: actor).fate == .goesThrough)
            let hold = try bench.keep(first, from: actor)
            let (fate, decision) = bench.fate(of: retry, from: actor)
            #expect(!decision.verdict.isStricter(than: .note) && fate == .isStopped, "\(what)")
            #expect(bench.holds.hold(bench.holds.flow(actor, to: retry)).keptStop?.hold == hold, "\(what)")
        }
    }

    /// The answer was for the address, and says nothing of where else the name leads.
    @Test func `the name is not kept stopped at another address, or where its address is not known`() throws {
        for (address, fate) in [(Address.v4("198.51.100.9"), KeptStopBench.Fate.goesThrough), (nil, .isAskedAbout)] {
            var bench = KeptStopBench(Self.evaluator)
            try bench.keep(Self.address, from: Self.session)
            let retry = Fixture.destination([Fixture.name("neighbor.example")], address: address)
            #expect(bench.fate(of: retry, from: Self.session).fate == fate)
        }
    }

    /// The answer was for the host, on a prompt that named it, and others are at its address.
    @Test func `another host at the address of a host that was kept stopped goes through`() throws {
        var bench = KeptStopBench(Self.evaluator)
        try bench.keep(KeptStopClaimTests.kept, from: Self.session)
        for (what, retry) in Self.leading {
            #expect(bench.fate(of: retry, from: Self.session).fate == .goesThrough, "\(what)")
        }
        #expect(bench.fate(of: KeptStopClaimTests.kept, from: Self.session).fate == .isStopped)
    }

    /// Nothing is known of where such a flow goes, so it says nothing of one that has a name.
    @Test func `a program kept stopped where nothing is known of the place is asked about at a name`() throws {
        var bench = KeptStopBench(Self.evaluator)
        try bench.keep(Places.nowhere, from: Self.session)
        let retry = Fixture.destination([Fixture.name("neighbor.example")], address: nil)
        #expect(bench.fate(of: retry, from: Self.session).fate == .isAskedAbout)
    }

    // MARK: What waits when the person answers

    /// Left to wait, an app's flow would pass by the default when nobody came to its prompt.
    @Test func `the answer ends a hold of the same program whose flows all go to that address`() throws {
        for actor in [Holder.signedApp, Holder.session()] {
            var bench = HoldBench()
            let bare = try bench.wait(bench.flow(actor, to: Self.address))
            let named = try bench.wait(bench.flow(actor, to: Self.neighbor))
            let elsewhere = Fixture.destination(
                [Fixture.name("moving.example")], address: Address.v4("198.51.100.9")
            )
            let moving = Fixture.named("moving.example")
            let both = try bench.wait(bench.flow(actor, to: elsewhere))
            #expect(try bench.wait(bench.flow(actor, to: moving)) == both)
            #expect(bench.answer(bare, .keepStopped).ends.map(\.hold) == [bare, named])
            // One of its flows goes elsewhere, and nobody has answered for that.
            #expect(bench.queue.prompt?.hold == both && bench.queue.count == 1)
            #expect(bench.hold(bench.flow(actor, to: Self.neighbor)).keptStop?.hold == bare)
        }
    }

    /// The person is asked about it, as they are about a retry of that session.
    @Test func `the answer leaves such a hold of another session of the agent`() throws {
        var bench = HoldBench()
        let bare = try bench.wait(bench.flow(Holder.session(1), to: Self.address))
        let other = try bench.wait(bench.flow(Holder.session(2), to: Self.neighbor))
        #expect(bench.answer(bare, .keepStopped).ends.map(\.hold) == [bare])
        #expect(bench.queue.prompt?.hold == other)
    }

    // MARK: What the person allows

    @Test func `allowing the address ends it for every name that leads there`() throws {
        var (bench, hold) = try KeptStopsTests.kept(to: Self.address)
        #expect(bench.keptStop(letThrough: bench.flow(to: Self.neighbor))?.hold == hold)
        bench.queue.allow(KeptStopsEndTests.grant(
            .actor(Fixture.agentActor), .address(Fixture.documentationAddress)
        ))
        #expect(bench.keptStop(letThrough: bench.flow(to: Self.neighbor)) == nil)
    }

    /// The person allowed that very host, wherever it is. Their answer for the address stands for the rest.
    @Test func `a grant or an entry for the host lets it through, and nothing else at the address`() throws {
        let host = Case.host("neighbor.example")
        let policies = [
            Case.policy(scopes: [Case.scope(onNew: .note)], grants: [Case.grant("neighbor.example")]),
            Case.policy(scopes: [Case.scope(mayReach: [host], onNew: .note)]),
        ]
        for policy in policies {
            var bench = KeptStopBench(Case.evaluator(policy))
            try bench.keep(Self.address, from: Self.session)
            let retry = bench.fate(of: Self.neighbor, from: Self.session)
            #expect(retry.fate == .goesThrough, "\(retry.decision.summary)")
            for other in [Self.address, Fixture.named("other.example")] {
                #expect(bench.fate(of: other, from: Self.session).fate == .isStopped)
            }
        }
    }
}
