// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Seeded streams of flows from few actors to few places, with answers in between.
@Suite("Hold queue: streams")
struct HoldQueueStreamTests {
    @Test func `one hold never has two actors, two destinations or two sets of choices`() {
        for seed in FuzzRun(defaultCount: 30).seeds {
            var random = TableRandom(seed: seed)
            var bench = HoldBench()
            var first: [HoldID: HeldFlow] = [:]

            func check(_ request: HoldRequest) {
                guard let opened = first[request.hold] else {
                    first[request.hold] = request.flow
                    return
                }
                #expect(HoldStream.isOneThing(opened, request.flow), "seed \(seed)")
                // So an answer to the hold never lets through a flow it would not be offered for alone.
                #expect(
                    HoldChoice.offered(for: opened, waiting: 1) == HoldChoice.offered(for: request.flow, waiting: 1),
                    "seed \(seed)"
                )
            }

            for _ in 0 ..< 300 {
                let flow = HoldStream.flow(&random, &bench)
                let admission = bench.hold(flow)
                #expect((admission.outcome == .notHeld) == flow.isOtherAccount, "seed \(seed)")
                if let request = admission.request {
                    check(request)
                }
                bench.clock.advance(microseconds: Int64(random.below(2_000_000)))
                if random.chance(12), let prompt = bench.queue.prompt {
                    bench.answer(prompt.hold, HoldStream.answer(prompt, &random)).left.forEach(check)
                }
                #expect(bench.queue.count <= HoldQueue.mostWaiting)
            }
        }
    }

    /// The app's queue is fed only by the filter's messages, and by what the app itself knows: whether its prompt can
    /// be seen. An answer names some of the flows that wait, as one given on a prompt drawn a while ago does.
    @Test func `an app that follows the filter's messages shows the filter's prompt`() {
        var left = 0
        for seed in FuzzRun(defaultCount: 30).seeds {
            var random = TableRandom(seed: seed)
            var filter = HoldBench()
            var app = HoldQueue(settings: .standard, sight: .inSight)
            var open: [ConnectionID] = []
            for _ in 0 ..< 200 {
                let admission = filter.hold(HoldStream.crowded(&random, &filter))
                app.follow(admission.ends)
                if let request = admission.request {
                    app.follow(request)
                    open.append(request.flow.flow)
                }
                #expect(app.prompt == filter.queue.prompt, "seed \(seed)")
                filter.clock.advance(microseconds: Int64(random.below(3_000_000)))
                if random.chance(3) {
                    // The app may look first; what it ends, the filter ends too.
                    _ = app.advance(to: filter.clock.now)
                }
                app.follow(filter.look())
                if random.chance(4), let closed = open.popLast() {
                    app.follow(filter.queue.flowClosed(closed, at: filter.clock.now))
                    app.follow(closed: closed)
                }
                if random.chance(8), let prompt = filter.queue.prompt {
                    let reply = filter.answer(prompt.hold, HoldStream.answer(prompt, &random))
                    app.follow(reply)
                    left += reply.left.count
                }
                if random.chance(10) {
                    // Another session of the crowded one's, as it were: what was kept stopped for it is forgotten.
                    filter.queue.sessionEnded(Holder.root())
                }
                if random.chance(8) {
                    // The app knows it first, and tells the filter with the moment.
                    let sight = random.pick([PromptSight.inSight, .inSight, .outOfSight, .outOfSight, .noApp])
                    let moment = filter.clock.now
                    _ = app.setSight(sight, at: moment)
                    filter.clock.advance(microseconds: Int64(random.below(5000)))
                    app.follow(filter.queue.setSight(sight, at: moment))
                }
                #expect(app.prompt == filter.queue.prompt, "seed \(seed)")
                #expect(app.count == filter.queue.count, "seed \(seed)")
            }
        }
        #expect(left > 100, "\(left) flows left waiting")
    }

    /// Allowing, by any choice and any change in review, ends the memory only for the destination it is for.
    @Test func `no answer ends what the person kept stopped at another destination`() throws {
        var checked = 0
        for seed in FuzzRun(defaultCount: 30).seeds {
            var random = TableRandom(seed: seed)
            var bench = HoldBench()
            var first: [HoldID: HeldFlow] = [:]
            var kept: [RetryKey: HeldFlow] = [:]
            for _ in 0 ..< 200 {
                if let request = bench.hold(HoldStream.flow(&random, &bench)).request, first[request.hold] == nil {
                    first[request.hold] = request.flow
                }
                bench.clock.advance(microseconds: Int64(random.below(300_000)))
                bench.look()
                guard random.chance(2), let prompt = bench.queue.prompt else { continue }
                let choice = random.pick(prompt.choices)
                let reply = try bench.choose(choice)
                #expect(reply.result == .taken)
                if choice == .keepStopped {
                    let flows = reply.ends.compactMap { first[$0.hold] }.filter { RetryKey($0).subject.canRepeat }
                    kept.merge(flows.map { (RetryKey($0), $0) }) { $1 }
                } else {
                    kept = kept.filter { $0.key.target != HoldTarget(prompt.first.key.destination) }
                }
                let forgotten = kept.values.count { !bench.isKeptStopped($0) }
                #expect(forgotten == 0, "seed \(seed), after \(choice)")
                checked += kept.count
            }
        }
        #expect(checked > 1000)
    }
}

/// Flows drawn from few actors and few destinations, so that many share a hold.
enum HoldStream {
    static let actors: [FlowActor] = [
        Holder.session(1), Holder.session(2), Holder.session(3, agent: Fixture.otherAgent),
        Holder.session(1, project: .unknown(.notReported)), Holder.signedApp, .possibleAgent(signature: Holder.app),
        .program, .notKnown, .system(strength: .observed), .system(strength: .incomplete),
    ]

    static let destinations: [FlowDestination] = [
        Fixture.named("a.example"), Fixture.named("b.example"), Fixture.named("printer"),
        Fixture.at(Address.v4("192.0.2.1")), Fixture.at(Address.v4("192.0.2.2")),
        Fixture.destination([Fixture.name("a.example", .dnsAnswer)], address: Address.v4("192.0.2.1")),
        Places.database, Places.cache, Places.unheld, Places.nowhere,
    ]

    static let reasons: [ReasonCode] = [.scored, .onNewFloor, .rule, .alwaysAsk, .outerSession]

    static func flow(_ random: inout TableRandom, _ bench: inout HoldBench) -> HeldFlow {
        bench.flow(
            random.pick(actors),
            to: random.pick(destinations),
            process: random.chance(5) ? .unknown(.notReported) : .known(Holder.process(Int32(random.below(3)))),
            isOtherAccount: random.chance(6),
            isBrowser: random.chance(4),
            reason: random.pick(reasons)
        )
    }

    /// Flows of which every second one is of one session to one host, so that its holds often have several.
    static func crowded(_ random: inout TableRandom, _ bench: inout HoldBench) -> HeldFlow {
        random.chance(2) ? bench.flow() : flow(&random, &bench)
    }

    /// Keep stopped, or an Allow once of some of the flows that wait: all of them, or as many as the prompt had drawn.
    static func answer(_ prompt: HoldPrompt, _ random: inout TableRandom) -> HoldResolution.Answer {
        guard !random.chance(2) else { return .keepStopped }
        return .allowOnce(Array(prompt.flows.prefix(1 + random.below(max(prompt.flows.count, 1)))))
    }

    /// Whether two flows are one actor's, in one session, to one place, held for one kind of reason, and alike in
    /// whether their place may be stored, read from the flows alone.
    static func isOneThing(_ one: HeldFlow, _ other: HeldFlow) -> Bool {
        guard one.key.actor == other.key.actor, place(one) == place(other), kind(one) == kind(other) else {
            return false
        }
        return switch one.key.actor {
        case .session: true
        case .program, .notKnown, .system(.incomplete):
            one.isBrowser == other.isBrowser && one.process.isKnown && one.process == other.process
        default: one.isBrowser == other.isBrowser
        }
    }

    /// The person's own kinds of asking and an enclosing session's limits each stand apart from the rest.
    private static func kind(_ held: HeldFlow) -> ReasonCode {
        [.rule, .alwaysAsk, .outerSession].contains(held.reason) ? held.reason : .scored
    }

    /// The name the flow itself gave, else its address, else nothing.
    private static func place(_ held: HeldFlow) -> String {
        if let name = held.key.destination.names.first(where: { $0.source == .flow }) {
            return name.name.untrusted
        }
        guard case let .known(remote) = held.key.destination.remote else { return "nowhere" }
        return "\(remote.address.octets):\(remote.port)"
    }
}
