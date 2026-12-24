// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What an answer covers where a flow has two targets, its address and its own name (`HoldTarget.all`), and what ends
/// it at each (policy-engine §6).
@Suite("Kept stops: a flow's address and its own name")
struct KeptStopTargetTests {
    static let kept = Fixture.destination([Fixture.name("drop.example")])
    static let address = Fixture.at(Fixture.documentationAddress)

    /// The kept host's flow, or another's at its address, with a server name that is not its own.
    static func claiming(_ own: String = "drop.example") -> FlowDestination {
        Fixture.destination([Fixture.name(own), Fixture.name("noted.example", .tlsClientHello)])
    }

    /// The hold whose answer would stop a flow to a destination, or `nil` if the person would be asked.
    static func stop(_ bench: inout HoldBench, _ destination: FlowDestination, _ pid: Int32 = 4242) -> HoldID? {
        let flow = bench.flow(Holder.session(pid), to: destination)
        guard case let .keptStopped(hold) = bench.queue.placement(of: flow, key: HoldKey(flow)) else { return nil }
        return hold
    }

    @Test func `the targets of a flow are its own, and the one it has without the server name`() {
        let named = HoldTarget(Self.kept)
        let bare = HoldTarget(Self.address)
        let same = Fixture.name("drop.example", .tlsClientHello)
        let second = [Fixture.name("drop.example"), Fixture.name("other.example")]
        #expect(HoldTarget.all(Self.kept) == [named])
        #expect(HoldTarget.all(Self.address) == [bare])
        #expect(HoldTarget.all(Self.claiming()) == [bare, named])
        #expect(HoldTarget.all(Fixture.destination([Fixture.name("drop.example"), same])) == [named])
        #expect(HoldTarget.all(Fixture.destination([same])) == [bare])
        #expect(HoldTarget.all(Fixture.destination(second)) == [bare, named])
        // Whatever name a flow has, on this Mac it goes to the address and the port.
        let cache = Fixture.destination(
            [Fixture.name("drop.example"), Fixture.name("noted.example", .tlsClientHello)],
            address: Address.v4("127.0.0.1"), port: 6379
        )
        #expect(HoldTarget.all(cache) == [HoldTarget(cache)])
    }

    @Test func `allowing what the prompt named ends all of it, and allowing the host ends it for the host`() throws {
        for (allowed, target, isAddress) in [
            (Grant.Destination.address(Fixture.documentationAddress), .address(Fixture.documentationAddress), true),
            (KeptStopsEndTests.host, DecisionCase.host("drop.example"), false),
        ] {
            let entry = ScopeEntry(target)
            for (change, reason) in [
                (KeptStopsEndTests.grant(.actor(Fixture.agentActor), allowed), ReasonCode.grant),
                (KeptStopsEndTests.addition(entry: entry), .inScope),
            ] {
                var (bench, hold) = try KeptStopsTests.kept(to: Self.claiming())
                #expect(Self.stop(&bench, Self.kept) == hold && Self.stop(&bench, Self.address) == hold)
                bench.queue.allow(change)
                #expect(bench.keptStop(letThrough: bench.flow(to: Self.kept, reason: reason)) == nil)
                #expect(Self.stop(&bench, Self.address) == (isAddress ? nil : hold))
                // What would be held for something else goes to the address all the same.
                #expect(Self.stop(&bench, Self.kept) == (isAddress ? nil : hold))
            }
        }
    }

    /// The first answer was for the host, on a prompt that named it. What is allowed at the address is for the address.
    @Test func `an answer for the host stays when a later one for the address is taken back`() throws {
        var bench = HoldBench()
        let bare = try bench.wait(bench.flow(to: Self.address))
        #expect(try bench.wait(bench.flow(to: Self.claiming())) == bare)
        let host = try bench.wait(bench.flow(to: Self.kept))
        bench.answer(host, .keepStopped)
        bench.answer(bare, .keepStopped)
        #expect(Self.stop(&bench, Self.kept) == host && Self.stop(&bench, Self.address) == bare)
        bench.queue.allow(KeptStopsEndTests.grant(
            .actor(Fixture.agentActor), .address(Fixture.documentationAddress)
        ))
        #expect(Self.stop(&bench, Self.address) == nil)
        #expect(Self.stop(&bench, Self.kept) == host && Self.stop(&bench, Self.claiming()) == host)
    }

    /// As for the prompt's own target: the review item of the two names the later one.
    @Test func `of two holds of one session on the prompt, a retry by its own name is counted on the later`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow(to: Self.claiming()))
        let later = try bench.wait(bench.flow(to: Self.claiming(), reason: .rule))
        #expect(first != later)
        bench.answer(first, .keepStopped)
        #expect(Self.stop(&bench, Self.kept) == later && Self.stop(&bench, Self.address) == later)
        #expect(bench.queue.keptStopCount == 1)
    }

    /// The prompt lists every session of the agent at the host. One whose program gave another server name is there
    /// too, and what is remembered for it is the host, not the address nobody was asked about.
    @Test func `the answer covers another session of the agent, whatever server name it gave`() throws {
        var bench = HoldBench()
        let named = try bench.wait(bench.flow(Holder.session(1), to: Self.kept))
        let other = try bench.wait(bench.flow(Holder.session(2), to: Self.claiming()))
        let another = try bench.wait(bench.flow(Holder.session(3, agent: Fixture.otherAgent), to: Self.claiming()))
        #expect(bench.answer(named, .keepStopped).ends.map(\.hold) == [named, other])
        #expect(bench.queue.prompt?.hold == another)
        #expect(Self.stop(&bench, Self.kept, 2) == other && Self.stop(&bench, Self.claiming(), 2) == other)
        #expect(Self.stop(&bench, Self.address, 2) == nil)
        #expect(Self.stop(&bench, Self.kept, 1) == named)
    }

    /// The other way round: the prompt names the address, and a flow with no server name waits under the host.
    @Test func `the answer covers a hold on the host of a flow that waited on the prompt`() throws {
        var bench = HoldBench()
        let bare = try bench.wait(bench.flow(to: Self.claiming()))
        let host = try bench.wait(bench.flow(to: Self.kept))
        let elsewhere = Fixture.destination(
            [Fixture.name("neighbor.example")], address: Address.v4("198.51.100.9")
        )
        let neighbor = try bench.wait(bench.flow(to: elsewhere))
        #expect(bench.answer(bare, .keepStopped).ends.map(\.hold) == [bare, host])
        #expect(bench.queue.prompt?.hold == neighbor && bench.queue.count == 1)
    }

    @Test func `past 256 answers the oldest is forgotten whole, however many names its flows had`() throws {
        func address(_ index: Int) -> InternetAddress {
            Address.v4("10.0.\(index / 250).\(index % 250 + 1)")
        }
        let server = Fixture.name("noted.example", .tlsClientHello)
        var bench = HoldBench()
        for index in 0 ... KeptStops.most {
            let names = ["a\(index).example", "b\(index).example"].map { name in
                Fixture.destination([Fixture.name(name), server], address: address(index))
            }
            let hold = try bench.wait(bench.flow(to: names[0]))
            #expect(try bench.wait(bench.flow(to: names[1])) == hold)
            bench.answer(hold, .keepStopped)
        }
        #expect(bench.queue.keptStopCount == KeptStops.most)
        for (index, isKept) in [(0, false), (1, true), (KeptStops.most, true)] {
            for name in ["a\(index).example", "b\(index).example"] {
                #expect((Self.stop(&bench, Fixture.named(name)) != nil) == isKept, "\(name)")
            }
            #expect((Self.stop(&bench, Fixture.at(address(index))) != nil) == isKept)
        }
    }

    /// What an app has waiting when the person answers once: flows with names of their own at one address, each with
    /// another server name, and as many with their own names alone. All but the first of the latter have a hold of
    /// their own, and the one answer ends them all.
    static let waiting = [(names: 15, answers: 17), (names: 1, answers: KeptStops.most - 1)]

    /// The app decides how many flows wait when the person answers. It must not decide how soon an older answer is
    /// forgotten.
    @Test(arguments: waiting)
    func `a kept stop outlasts 255 answers, however many holds each of them ended`(
        _ waiting: (names: Int, answers: Int)
    ) throws {
        let server = Fixture.name("noted.example", .tlsClientHello)
        var (bench, kept) = try KeptStopsTests.kept(Holder.signedApp, to: Self.kept)
        for answer in 1 ... waiting.answers {
            let address = Address.v4("10.0.\(answer / 250).\(answer % 250 + 1)")
            let names = (1 ... waiting.names).map { Fixture.name("n\(answer)-\($0).example") }
            let flows = names.map { [$0, server] } + names.map { [$0] }
            let holds = try flows.map { names in
                try bench.wait(bench.flow(Holder.signedApp, to: Fixture.destination(names, address: address)))
            }
            #expect(bench.answer(holds[0], .keepStopped).ends.count == waiting.names + 1)
        }
        #expect(bench.hold(bench.flow(Holder.signedApp, to: Self.kept)).keptStop?.hold == kept)
    }

    @Test func `it is gone with its session, and after an hour with none`() throws {
        var (bench, _) = try KeptStopsTests.kept(to: Self.claiming())
        bench.queue.sessionEnded(Holder.root())
        #expect(bench.queue.keptStopCount == 0)
        #expect(Self.stop(&bench, Self.kept) == nil)
        var (app, hold) = try KeptStopsTests.kept(Holder.signedApp, to: Self.claiming())
        app.clock.advance(microseconds: KeptStopsTests.hour - 1)
        #expect(app.hold(app.flow(Holder.signedApp, to: Self.kept)).keptStop?.hold == hold)
        app.clock.advance(microseconds: 1)
        #expect(app.hold(app.flow(Holder.signedApp, to: Self.kept)).request != nil)
    }
}
