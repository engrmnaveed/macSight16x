// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What binds a hold: one subject, one account and one destination (policy-engine §6, §11).
@Suite("Hold queue: joining")
struct HoldQueueJoinTests {
    /// The one place that decides (policy-engine §6): a change to what a retry gets is a change there.
    @Test func `placement gives the earlier answer, a hold to join, a hold of its own or the default`() throws {
        var bench = HoldBench()
        let flow = bench.flow()
        let key = HoldKey(flow)
        #expect(bench.queue.placement(of: flow, key: key) == .opens)
        let hold = try bench.wait(flow)
        #expect(bench.queue.placement(of: bench.flow(), key: key) == .joins(0))
        bench.answer(hold, .keepStopped)
        #expect(bench.queue.placement(of: bench.flow(), key: key) == .keptStopped(hold))
        let alone = HoldQueue(settings: .standard, hasApp: false)
        #expect(alone.placement(of: flow, key: key) == .endsAtOnce(.noApp(.stop)))
    }

    @Test func `a flow of the same session to the same host joins, whatever its address or reason`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        bench.clock.advance(seconds: 4)
        let elsewhere = Fixture.destination([Fixture.name("drop.example")], address: Address.v4("198.51.100.9"))
        let admission = bench.hold(bench.flow(to: elsewhere, reason: .alwaysAsk))
        #expect(admission.request?.hold == hold)
        #expect(bench.queue.count == 1)
        #expect(bench.queue.prompt?.flowsWaiting == 2)
        // The terms are the hold's own, from its first pause.
        #expect(admission.request?.terms.latest == ManualClock.start + 60_000_000)
        #expect(bench.queue.prompt?.deadline == ManualClock.start + 30_000_000)
    }

    static let named = [Fixture.name("drop.example")]
    static let someAddress = Address.v4("192.0.2.1")
    static let database = Fixture.destination(address: Address.v4("127.0.0.1"), port: 5432)

    /// Pairs that share neither a hold nor a prompt.
    static let apart: [FlowPair] = [
        FlowPair("another agent", { $0.flow() }, { $0.flow(Holder.session(agent: Fixture.otherAgent)) }),
        FlowPair("another account", { $0.flow() }, { $0.flow(isOtherAccount: true) }),
        FlowPair("another host", { $0.flow() }, { $0.flow(to: Fixture.named("other.example")) }),
        FlowPair("a host under the host", { $0.flow() }, { $0.flow(to: Fixture.named("a.drop.example")) }),
        FlowPair("another direction", { $0.flow() }, {
            $0.flow(to: Fixture.destination(named, direction: .known(.inbound)))
        }),
        FlowPair("a claimed name, which is no name", { $0.flow() }, {
            $0.flow(to: Fixture.destination([Fixture.name("drop.example", .tlsClientHello)]))
        }),
        FlowPair("another address with no name", { $0.flow(to: Fixture.at(someAddress)) }, {
            $0.flow(to: Fixture.at(Address.v4("192.0.2.2")))
        }),
        FlowPair("another port of this Mac", { $0.flow(to: database) }, {
            $0.flow(to: Fixture.destination(address: Address.v4("127.0.0.1"), port: 6379))
        }),
        FlowPair("neither a name nor an address", { $0.flow(to: Fixture.destination(address: nil)) }, {
            $0.flow(to: Fixture.destination(address: nil))
        }),
        FlowPair(
            "another process of an unsigned program",
            { $0.flow(.program, process: .known(Holder.process(1))) },
            { $0.flow(.program, process: .known(Holder.process(2))) }
        ),
        FlowPair(
            "a program with no known process",
            { $0.flow(.program, process: .unknown(.notReported)) },
            { $0.flow(.program, process: .unknown(.notReported)) }
        ),
    ]

    @Test(arguments: apart)
    func `flows that differ in subject, account or destination share nothing`(_ pair: FlowPair) throws {
        var bench = HoldBench()
        let first = try bench.wait(pair.first(&bench))
        let second = try bench.wait(pair.second(&bench))
        #expect(first != second)
        #expect(bench.queue.prompt?.hold == first)
        #expect(bench.queue.prompt?.alsoWaiting == [])
    }

    @Test func `two sessions of one agent have a hold each and share the prompt`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow(Holder.session(1)))
        let second = try bench.wait(bench.flow(Holder.session(2)))
        #expect(first != second)
        #expect(bench.queue.prompt?.hold == first)
        #expect(bench.queue.prompt?.flowsWaiting == 1)
        #expect(bench.queue.prompt?.alsoWaiting == [second])
    }

    /// Pairs that share a hold.
    static let together: [FlowPair] = [
        FlowPair("one address, as IPv4 and as IPv4-mapped IPv6", { $0.flow(to: Fixture.at(someAddress)) }, {
            $0.flow(to: Fixture.at(Address.v6("::ffff:192.0.2.1")))
        }),
        FlowPair("one address, with and without a claimed name", { $0.flow(to: Fixture.at(someAddress)) }, {
            $0.flow(to: Fixture.destination([Fixture.name("model.example", .tlsClientHello)], address: someAddress))
        }),
        FlowPair("one port of this Mac, whatever it is called", { $0.flow(to: database) }, {
            $0.flow(to: Fixture.destination(named, address: Address.v4("127.0.0.1"), port: 5432))
        }),
        FlowPair("one process of an unsigned program", { $0.flow(.program) }, { $0.flow(.program) }),
        FlowPair("one signed app in two processes", { $0.flow(.app(signature: Holder.app)) }, {
            $0.flow(.app(signature: Holder.app), process: .known(Holder.process(9)))
        }),
        FlowPair("one host the policy cannot name, at one address", { $0.flow(to: Fixture.named("printer")) }, {
            $0.flow(to: Fixture.named("printer"))
        }),
    ]

    @Test(arguments: together)
    func `flows with one subject, account and destination share a hold`(_ pair: FlowPair) throws {
        var bench = HoldBench()
        let first = try bench.wait(pair.first(&bench))
        let second = try bench.wait(pair.second(&bench))
        #expect(first == second)
        #expect(bench.queue.prompt?.flowsWaiting == 2)
    }

    @Test func `the 33rd flow opens another hold on the same prompt`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        for _ in 1 ..< 32 {
            #expect(try bench.wait(bench.flow()) == hold)
        }
        let more = try bench.wait(bench.flow())
        #expect(more != hold)
        #expect(bench.queue.prompt?.flowsWaiting == 32)
        #expect(bench.queue.prompt?.alsoWaiting == [more])
        // Allow once lets through the 32 and asks about the next.
        let reply = bench.answer(hold, .allowOnce)
        #expect(reply.ends.map(\.flows.count) == [32])
        #expect(bench.queue.prompt?.hold == more)
    }

    @Test func `a flow held twice is one flow`() throws {
        var bench = HoldBench()
        let flow = bench.flow()
        let first = try bench.wait(flow)
        let second = try bench.wait(flow)
        #expect(first == second)
        #expect(bench.queue.prompt?.flowsWaiting == 1)
    }

    @Test func `a hold whose program gave up waits for a retry, and allow once is not offered meanwhile`() throws {
        var bench = HoldBench()
        let flow = bench.flow()
        let hold = try bench.wait(flow)
        bench.clock.advance(seconds: 2)
        #expect(bench.queue.flowClosed(flow.flow, at: bench.clock.now).isEmpty)
        #expect(bench.queue.prompt?.hold == hold)
        #expect(bench.queue.prompt?.flowsWaiting == 0)
        #expect(bench.queue.prompt?.choices == [.keepStopped, .allowForSession, .addToScope])
        #expect(bench.answer(hold, .allowOnce) == HoldReply(result: .choiceNotOffered, ends: []))
        let retry = bench.flow()
        #expect(try bench.wait(retry) == hold)
        let end = try #require(bench.answer(hold, .allowOnce).ends.first)
        #expect(end.flows == [retry.flow])
        #expect(end.joined == 2)
    }
}

/// Seeded streams of flows from few actors to few places, with answers in between.
@Suite("Hold queue: streams")
struct HoldQueueStreamTests {
    @Test func `one hold never has two subjects, two accounts or two destinations`() {
        for seed in FuzzRun(defaultCount: 60).seeds {
            var random = TableRandom(seed: seed)
            var bench = HoldBench()
            var first: [HoldID: HeldFlow] = [:]
            for _ in 0 ..< 300 {
                let flow = HoldStream.flow(&random, &bench)
                if let request = bench.hold(flow).request {
                    if let opened = first[request.hold] {
                        #expect(HoldStream.isOneThing(opened, flow), "seed \(seed)")
                    } else {
                        first[request.hold] = flow
                    }
                }
                bench.clock.advance(microseconds: Int64(random.below(2_000_000)))
                if random.chance(12), let hold = bench.queue.prompt?.hold {
                    bench.answer(hold, random.chance(2) ? .keepStopped : .allowOnce)
                }
                #expect(bench.queue.count <= HoldQueue.mostWaiting)
            }
        }
    }

    /// The app's queue is fed only by the filter's messages.
    @Test func `an app that follows the filter's messages shows the filter's prompt`() {
        for seed in FuzzRun(defaultCount: 60).seeds {
            var random = TableRandom(seed: seed)
            var filter = HoldBench()
            var app = HoldQueue(settings: .standard, hasApp: true)
            for _ in 0 ..< 200 {
                let admission = filter.hold(HoldStream.flow(&random, &filter))
                app.follow(admission.ends)
                if let request = admission.request {
                    app.follow(request)
                }
                #expect(app.prompt == filter.queue.prompt, "seed \(seed)")
                filter.clock.advance(microseconds: Int64(random.below(3_000_000)))
                if random.chance(3) {
                    // The app may look first; what it ends, the filter ends too.
                    _ = app.advance(to: filter.clock.now)
                }
                app.follow(filter.look())
                if random.chance(8), let prompt = filter.queue.prompt {
                    app.follow(filter.answer(prompt.hold, random.chance(2) ? .keepStopped : .allowOnce).ends)
                }
                #expect(app.prompt == filter.queue.prompt, "seed \(seed)")
            }
        }
    }
}

/// Flows drawn from few actors and few destinations, so that many share a hold.
enum HoldStream {
    static let actors: [FlowActor] = [
        Holder.session(1), Holder.session(2), Holder.session(3, agent: Fixture.otherAgent),
        .app(signature: Holder.app), .possibleAgent(signature: Holder.app), .program, .notKnown,
        .system(strength: .observed), .system(strength: .incomplete),
    ]

    static let destinations: [FlowDestination] = [
        Fixture.named("a.example"), Fixture.named("b.example"), Fixture.named("printer"),
        Fixture.at(Address.v4("192.0.2.1")), Fixture.at(Address.v4("192.0.2.2")),
        Fixture.destination([Fixture.name("a.example", .dnsAnswer)], address: Address.v4("192.0.2.1")),
        Fixture.destination(address: Address.v4("127.0.0.1"), port: 5432), Fixture.destination(address: nil),
    ]

    static func flow(_ random: inout TableRandom, _ bench: inout HoldBench) -> HeldFlow {
        bench.flow(
            random.pick(actors),
            to: random.pick(destinations),
            process: random.chance(5) ? .unknown(.notReported) : .known(Holder.process(Int32(random.below(3)))),
            isOtherAccount: random.chance(6)
        )
    }

    /// Whether two flows are one actor's, in one session and account, to one place, read from the flows alone.
    static func isOneThing(_ one: HeldFlow, _ other: HeldFlow) -> Bool {
        guard one.key.actor == other.key.actor, one.isOtherAccount == other.isOtherAccount,
              place(one) != nil, place(one) == place(other)
        else { return false }
        return switch one.key.actor {
        case .program, .notKnown, .system(.incomplete): one.process.isKnown && one.process == other.process
        default: true
        }
    }

    /// The name the flow itself gave, else its address, else nothing.
    private static func place(_ held: HeldFlow) -> String? {
        if let name = held.key.destination.names.first(where: { $0.source == .flow }) {
            return name.name.untrusted
        }
        guard case let .known(remote) = held.key.destination.remote else { return nil }
        return "\(remote.address.octets):\(remote.port)"
    }
}
