// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// An Allow once lets through the flows its prompt had drawn and no other, however late another joined
/// (policy-engine §6).
@Suite("Hold queue: what the prompt had drawn")
struct HoldDrawnTests {
    /// A hold whose prompt was drawn with some flows, and that others joined five seconds later.
    struct Drawn {
        var bench: HoldBench
        let prompt: HoldPrompt
        let later: [HeldFlow]

        init(
            _ drawn: [HoldAmount] = [.atStart],
            later: [HoldAmount] = [.atStart],
            settings: PolicySettings = .standard
        ) throws {
            bench = HoldBench(settings: settings)
            for amount in drawn {
                bench.hold(bench.flow(amount: amount))
            }
            prompt = try #require(bench.queue.prompt)
            bench.clock.advance(seconds: 5)
            var joined: [HeldFlow] = []
            for (index, amount) in later.enumerated() {
                let flow = bench.flow(to: Places.host("drop.example", port: UInt16(8000 + index)), amount: amount)
                #expect(try bench.wait(flow) == prompt.hold)
                joined.append(flow)
            }
            self.later = joined
        }

        /// The answer of the prompt as it was drawn.
        mutating func allowOnce() -> HoldReply {
            bench.answer(prompt.hold, .allowOnce(prompt.flows))
        }
    }

    @Test func `a flow that joined after the prompt was drawn stays held`() throws {
        var drawn = try Drawn(later: [.atStart, .midFlow(alreadySent: 9, attempted: .known(400))])
        let reply = drawn.allowOnce()
        #expect(reply.result == .taken)
        #expect(reply.ends.map(\.hold) == [drawn.prompt.hold])
        #expect(reply.ends.map(\.ending) == [.allowedOnce])
        #expect(reply.ends.map(\.flows) == [drawn.prompt.flows])
        // The others wait together, on a hold of their own that the app is told of.
        #expect(reply.left.map(\.flow) == drawn.later)
        let hold = try #require(reply.left.first?.hold)
        #expect(hold != drawn.prompt.hold)
        #expect(reply.left.allSatisfy { $0.hold == hold })
        #expect(drawn.bench.queue.count == 1)
        // And the prompt asks about them, and says nothing of what was let through.
        let prompt = try #require(drawn.bench.queue.prompt)
        #expect(prompt.hold == hold)
        #expect(prompt.first == drawn.later[0])
        #expect(prompt.flows == drawn.later.map(\.flow))
        #expect(prompt.ports == [8000, 8001])
        #expect(prompt.amounts == HoldAmounts(attempted: 400, hasNotKnown: true, alreadySent: 9))
        #expect(prompt.flowsJoined == 2)
        #expect(prompt.choices == HoldChoice.allCases)
    }

    @Test func `what an answer left waiting has its own countdown and its own cap`() throws {
        var drawn = try Drawn()
        drawn.bench.clock.advance(seconds: 20)
        let reply = drawn.allowOnce()
        // Paused at 5 seconds and shown at 25: a whole countdown from then, within 60 seconds of its own pause.
        #expect(reply.left.first?.terms.latest == ManualClock.start + 65_000_000)
        #expect(drawn.bench.queue.prompt?.deadline == ManualClock.start + 55_000_000)
        drawn.bench.clock.advance(microseconds: 29_999_999)
        #expect(drawn.bench.look().isEmpty)
        drawn.bench.clock.advance(microseconds: 1)
        let end = try #require(drawn.bench.look().first)
        #expect(end.flows == drawn.later.map(\.flow))
        #expect(end.ending == .timedOut(.stop))
        #expect(end.wasShown)
    }

    @Test func `a flow left waiting by one answer after another still ends at its cap`() throws {
        var bench = HoldBench()
        let oldest = bench.flow()
        bench.hold(oldest)
        for _ in 0 ..< 5 {
            bench.clock.advance(seconds: 10)
            bench.hold(bench.flow())
            let prompt = try #require(bench.queue.prompt)
            let reply = bench.answer(prompt.hold, .allowOnce(prompt.flows.filter { $0 != oldest.flow }))
            #expect(reply.left.map(\.flow) == [oldest])
            #expect(reply.left.first?.terms.latest == oldest.paused.steady + 60_000_000)
        }
        #expect(bench.queue.prompt?.deadline == oldest.paused.steady + 60_000_000)
        bench.clock.advance(seconds: 10)
        #expect(bench.look().map(\.flows) == [[oldest.flow]])
    }

    /// Its flows were paused under the older settings. A cap made shorter would else have ended them at 10 seconds,
    /// before the answer, with nobody asked.
    @Test func `a setting changed since a flow was paused is not for what an answer left waiting`() throws {
        var drawn = try Drawn()
        let older = drawn.bench.queue.settings
        drawn.bench.queue.settings = try PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 5, holdCapSeconds: 5, agentTimeout: .pass, appTimeout: .pass
        )
        drawn.bench.clock.advance(seconds: 16)
        let reply = drawn.allowOnce()
        #expect(reply.left.map(\.terms) == [HoldTerms(settings: older, for: drawn.later[0])])
        #expect(drawn.bench.look().isEmpty)
        #expect(drawn.bench.queue.prompt?.deadline == ManualClock.start + 51_000_000)
        drawn.bench.clock.advance(seconds: 30)
        let end = try #require(drawn.bench.look().first)
        #expect(end.ending == .timedOut(.stop))
        #expect(end.wasShown)
    }

    /// The older cap was 20 seconds, and still is for a flow paused at 5.
    @Test func `nor does a cap made longer keep it waiting longer`() throws {
        var drawn = try Drawn(settings: PolicySettings(
            noteFrom: 3, holdFrom: 6, holdTimeoutSeconds: 20, holdCapSeconds: 20, agentTimeout: .stop, appTimeout: .pass
        ))
        drawn.bench.queue.settings = .standard
        drawn.bench.clock.advance(seconds: 10)
        #expect(drawn.allowOnce().left.first?.terms.latest == ManualClock.start + 25_000_000)
        #expect(drawn.bench.queue.prompt?.deadline == ManualClock.start + 25_000_000)
    }

    /// No list of flows, and no order they came in, gives what is left an end that was over when it was answered.
    @Test func `what is left never ends before the hold that was answered would have`() throws {
        var bench = HoldBench()
        let early = bench.flow()
        bench.clock.advance(seconds: 8)
        let first = bench.flow()
        let hold = try bench.wait(first)
        #expect(try bench.wait(early) == hold)
        let deadline = first.paused.steady + 60_000_000
        let reply = bench.answer(hold, .allowOnce([first.flow]))
        #expect(reply.left.map(\.flow) == [early])
        #expect(reply.left.map(\.terms.latest) == [deadline])
    }

    // MARK: What the answer names

    @Test func `a drawn flow that closed is passed over, and the rest go through`() throws {
        var drawn = try Drawn([.atStart, .atStart, .atStart])
        _ = drawn.bench.queue.flowClosed(drawn.prompt.flows[0], at: drawn.bench.clock.now)
        let reply = drawn.allowOnce()
        #expect(reply.ends.map(\.flows) == [Array(drawn.prompt.flows.dropFirst())])
        #expect(reply.left.map(\.flow) == drawn.later)
    }

    @Test func `with every drawn flow closed the answer is for nothing, and nothing changes`() throws {
        var drawn = try Drawn()
        _ = drawn.bench.queue.flowClosed(drawn.prompt.flows[0], at: drawn.bench.clock.now)
        let before = drawn.bench.queue
        #expect(drawn.allowOnce() == HoldReply(result: .choiceNotOffered, ends: []))
        #expect(drawn.bench.queue == before)
        #expect(drawn.bench.queue.prompt?.flows == drawn.later.map(\.flow))
    }

    @Test func `an answer that names no flow, or none of this hold, changes nothing`() throws {
        var bench = HoldBench()
        let hold = try bench.wait(bench.flow())
        let elsewhere = bench.flow(to: Fixture.named("other.example"))
        bench.hold(elsewhere)
        let before = bench.queue
        for flows in [[], [ConnectionID(rawValue: Fixture.id(1))], [elsewhere.flow]] {
            #expect(bench.answer(hold, .allowOnce(flows)) == HoldReply(result: .choiceNotOffered, ends: []))
            #expect(bench.queue == before)
        }
    }

    @Test func `an answer lets through only its own hold's flows, each once, whatever else it names`() throws {
        var drawn = try Drawn()
        let elsewhere = drawn.bench.flow(to: Fixture.named("other.example"))
        let other = try drawn.bench.wait(elsewhere)
        let flows = drawn.prompt.flows + drawn.prompt.flows + [elsewhere.flow, ConnectionID(rawValue: Fixture.id(1))]
        let reply = drawn.bench.answer(drawn.prompt.hold, .allowOnce(flows))
        #expect(reply.ends.map(\.flows) == [drawn.prompt.flows])
        #expect(reply.left.map(\.flow) == drawn.later)
        #expect(drawn.bench.allowOnce(all: other).ends.map(\.flows) == [[elsewhere.flow]])
    }

    /// Those answers reach the destination their control names, and not a number of flows.
    @Test(arguments: [HoldChoice.keepStopped, .allowForSession, .addToScope])
    func `any other answer covers the whole hold, drawn or not`(_ choice: HoldChoice) throws {
        var drawn = try Drawn()
        let reply = try drawn.bench.choose(choice)
        #expect(reply.ends.map(\.flows) == [drawn.prompt.flows + drawn.later.map(\.flow)])
        #expect(reply.left.isEmpty)
        #expect(drawn.bench.queue.prompt == nil)
    }

    // MARK: Its place and its counts

    @Test func `what an answer left waiting comes after the holds that were paused before it`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow())
        let drawn = try #require(bench.queue.prompt?.flows)
        bench.clock.advance(seconds: 1)
        let before = try bench.wait(bench.flow(to: Fixture.named("before.example")))
        bench.clock.advance(seconds: 1)
        #expect(try bench.wait(bench.flow()) == first)
        bench.clock.advance(seconds: 1)
        let after = try bench.wait(bench.flow(to: Fixture.named("after.example")))
        let left = try #require(bench.answer(first, .allowOnce(drawn)).left.first?.hold)
        var order: [HoldID] = []
        while let hold = bench.queue.prompt?.hold {
            order.append(hold)
            bench.answer(hold, .keepStopped)
        }
        #expect(order == [before, left, after])
    }

    @Test func `what an answer left waiting is asked about next if nothing was paused before it`() throws {
        var drawn = try Drawn()
        drawn.bench.clock.advance(seconds: 1)
        drawn.bench.hold(drawn.bench.flow(to: Fixture.named("after.example")))
        let left = try #require(drawn.allowOnce().left.first?.hold)
        #expect(drawn.bench.queue.prompt?.hold == left)
    }

    @Test func `what an answer left waiting does not take the prompt from the hold it names`() throws {
        var bench = HoldBench()
        let first = try bench.wait(bench.flow())
        bench.clock.advance(seconds: 1)
        // An answer to a hold the prompt does not name yet.
        let drawn = bench.flow(to: Fixture.named("queued.example"))
        let queued = try bench.wait(drawn)
        bench.clock.advance(seconds: 1)
        bench.hold(bench.flow(to: Fixture.named("queued.example")))
        let shown = try #require(bench.queue.prompt?.deadline)
        let left = try #require(bench.answer(queued, .allowOnce([drawn.flow])).left.first?.hold)
        #expect(bench.queue.prompt?.hold == first)
        #expect(bench.queue.prompt?.deadline == shown)
        bench.allowOnce(all: first)
        #expect(bench.queue.prompt?.hold == left)
    }

    /// Splitting a hold takes no more places, in the filter's queue or in the app's: what is left takes the place of
    /// the hold that ended.
    @Test func `a full queue has room for what an answer left waiting`() throws {
        var bench = HoldBench()
        var app = HoldQueue(settings: .standard, sight: .inSight)
        let named = bench.flow()
        for flow in [named, bench.flow()] + (1 ..< HoldQueue.mostWaiting).map({ bench.flow(Holder.otherApp($0)) }) {
            try app.follow(#require(bench.hold(flow).request))
        }
        #expect(bench.queue.count == HoldQueue.mostWaiting)
        let first = try #require(bench.queue.prompt?.hold)
        let reply = bench.answer(first, .allowOnce([named.flow]))
        #expect(reply.left.count == 1)
        app.follow(reply)
        #expect(bench.queue.count == HoldQueue.mostWaiting)
        #expect(app == bench.queue)
    }

    @Test func `every flow is counted on one hold`() throws {
        var drawn = try Drawn([.atStart, .atStart], later: [.atStart, .atStart, .atStart])
        // One of each closed, and still counts as having joined.
        _ = drawn.bench.queue.flowClosed(drawn.prompt.flows[1], at: drawn.bench.clock.now)
        let reply = drawn.allowOnce()
        #expect(reply.ends.map(\.joined) == [2])
        _ = drawn.bench.queue.flowClosed(drawn.later[2].flow, at: drawn.bench.clock.now)
        let hold = try #require(reply.left.first?.hold)
        #expect(drawn.bench.answer(hold, .keepStopped).ends.map(\.joined) == [3])
    }
}
