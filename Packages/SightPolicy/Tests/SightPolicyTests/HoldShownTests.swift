// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Which flows a record says the person was asked about: of a hold they answered, those the prompt had drawn when they
/// chose, and no other (policy-engine §6).
@Suite("Hold queue: which flows were shown")
struct HoldShownTests {
    /// An answer of each kind to a prompt.
    static func answer(_ choice: HoldChoice, to prompt: HoldPrompt, _ bench: HoldBench) throws -> HoldReply {
        var bench = bench
        return try answer(choice, to: prompt, &bench)
    }

    static func answer(_ choice: HoldChoice, to prompt: HoldPrompt, _ bench: inout HoldBench) throws -> HoldReply {
        let answer: HoldResolution.Answer = switch choice {
        case .keepStopped: .keepStopped
        case .allowOnce: .allowOnce(prompt.flows)
        case .allowForSession: try .allowForSession(bench.grant())
        case .addToScope: .addToScope
        }
        return bench.answer(prompt.hold, answer, drawn: prompt.drawn)
    }

    /// Even one on a hold that was not named itself: the prompt they answered had listed it.
    @Test func `a flow the prompt had drawn is never said to have gone unasked`() throws {
        for choice in HoldChoice.allCases {
            var bench = HoldBench()
            bench.hold(bench.flow(Holder.session(1)))
            bench.hold(bench.flow(Holder.session(1)))
            bench.hold(bench.flow(Holder.session(2)))
            let ends = try bench.choose(choice).ends
            #expect(ends.map(\.flowsShown) == (choice == .keepStopped ? [2, 1] : [2]))
            #expect(ends.allSatisfy { $0.flowsNotShown == 0 })
        }
    }

    /// Where a flow comes to between the drawing and the click.
    enum Late: CaseIterable, Sendable {
        /// It joins the hold the prompt names.
        case onTheNamedHold
        /// It joins another hold the prompt lists.
        case onAListedHold
        /// It opens a hold of the same session, since the one the prompt names takes no more.
        case onAHoldPastTheLimit
        /// It opens a hold of another session of the agent.
        case onAnotherSessionsHold

        func flow(_ bench: inout HoldBench) -> HeldFlow {
            switch self {
            case .onTheNamedHold, .onAHoldPastTheLimit: bench.flow()
            case .onAListedHold: bench.flow(reason: .rule)
            case .onAnotherSessionsHold: bench.flow(Holder.session(9))
            }
        }

        /// Whether an answer to the hold of the first flows ends this one's too.
        func isCovered(by choice: HoldChoice) -> Bool {
            switch choice {
            case .keepStopped: true
            case .allowOnce: false
            case .allowForSession: self != .onAnotherSessionsHold
            // An entry would not have prevented a hold of the person's own rule.
            case .addToScope: self == .onTheNamedHold || self == .onAHoldPastTheLimit
            }
        }
    }

    /// Whatever the answer is, and wherever the late flow waits.
    @Test(arguments: HoldChoice.allCases, Late.allCases)
    func `a flow that came after the prompt was drawn was not shown`(_ choice: HoldChoice, _ late: Late) throws {
        var bench = HoldBench()
        let named = late == .onAHoldPastTheLimit ? WaitingHold.mostFlows : 2
        for _ in 0 ..< named {
            bench.hold(bench.flow())
        }
        // Listed on the prompt: the same session, held for another kind of reason.
        bench.hold(bench.flow(reason: .rule))
        let prompt = try #require(bench.queue.prompt)
        #expect(prompt.alsoWaiting.count == 1)
        let comer = late.flow(&bench)
        bench.hold(comer)
        let ends = try Self.answer(choice, to: prompt, bench).ends
        #expect(ends.first?.flowsShown == named)
        for end in ends {
            let unseen = end.flows.contains(comer.flow) ? 1 : 0
            #expect(end.flowsNotShown == unseen)
            #expect(end.flowsShown == end.flows.count - unseen)
        }
        #expect(ends.contains { $0.flows.contains(comer.flow) } == late.isCovered(by: choice))
    }

    /// Another session's hold that came between the prompt being drawn and the click. It is stopped, and so are its
    /// retries, and the item it leaves says that the person was not asked about it.
    @Test func `what Keep stopped covers unseen leaves an item that says so, and counts its retries`() throws {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.session(1)))
        let listed = try bench.wait(bench.flow(Holder.session(2)))
        let prompt = try #require(bench.queue.prompt)
        #expect(prompt.alsoWaiting == [listed])
        let unseen = try bench.wait(bench.flow(Holder.session(3)))
        let ends = try Self.answer(.keepStopped, to: prompt, &bench).ends
        #expect(ends.map(\.hold) == [prompt.hold, listed, unseen])
        #expect(ends.map(\.ending) == [.keptStopped, .keptStopped, .keptStopped])
        #expect(ends.map(\.flowsShown) == [1, 1, 0])
        #expect(ends.map(\.flowsNotShown) == [0, 0, 1])

        let retry = try #require(bench.hold(bench.flow(Holder.session(3))).keptStop)
        #expect(retry.hold == unseen)
        var item = try ReviewItem(id: ReviewItemID(rawValue: Fixture.id(3)), #require(ends.last))
        item.count(retry)
        #expect(item.cause == .held(.keptStopped))
        #expect(item.flows == 2)
        #expect(item.flowsShown == 0 && item.flowsNotShown == 1)
    }

    // MARK: Flows in neither number

    /// The person did it themselves, to every hold there was, and it was no answer to a prompt.
    @Test func `a pause says nothing of whether they were asked`() {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.session(3)))
        bench.hold(bench.flow(Holder.session(3), to: Fixture.named("other.example")))
        let ends = bench.queue.pause(nil, at: bench.clock.now)
        #expect(ends.count == 2)
        #expect(ends.allSatisfy { $0.flowsShown == 0 && $0.flowsNotShown == 0 })
    }

    /// The program gave up on two of three, so an answer is not for them. Where nobody was asked about the hold at
    /// all, that is so of them too.
    @Test(arguments: [PromptSight.inSight, .outOfSight], [true, false])
    func `a flow that closed is not counted as shown`(_ sight: PromptSight, isAnswered: Bool) throws {
        var bench = HoldBench(sight: sight)
        let gone = [bench.flow(), bench.flow()]
        let left = bench.flow()
        for flow in gone + [left] {
            bench.hold(flow)
        }
        for flow in gone {
            _ = bench.queue.flowClosed(flow.flow, at: bench.clock.now)
        }
        bench.clock.advance(seconds: isAnswered ? 2 : 60)
        let end = try #require(isAnswered ? bench.choose(.keepStopped).ends.first : bench.look().first)
        let wasAsked = isAnswered || sight == .inSight
        #expect(end.joined == 3 && end.flows == [left.flow])
        #expect(end.flowsShown == (wasAsked ? 1 : 0))
        #expect(end.flowsNotShown == (wasAsked ? 0 : 3))
    }

    // MARK: In review

    /// 33 connections of one session to one place: 32 on the hold the prompt names, and one that came after it was
    /// drawn. The answer ends both holds at one moment, and they make one item.
    @Test(arguments: [HoldChoice.keepStopped, .allowForSession, .addToScope])
    func `an item of one answer says how many the person was asked about and how many not`(
        _ choice: HoldChoice
    ) throws {
        var bench = ReviewBench()
        bench.hold(more: WaitingHold.mostFlows)
        let prompt = try #require(bench.flows.queue.prompt)
        bench.hold(more: 1)
        let ends = try Self.answer(choice, to: prompt, bench.flows).ends
        #expect(ends.count == 2)
        bench.end(ends)
        #expect(bench.queue.items.map(\.flows) == [33])
        #expect(bench.queue.items.map(\.flowsShown) == [32])
        #expect(bench.queue.items.map(\.flowsNotShown) == [1])
    }

    /// Whatever comes later, each flow stays in the number it is in: an answer now does not mean that they were asked
    /// about an earlier flow, nor does a hold nobody saw take back that they were.
    @Test func `an item adds up the two numbers over every hold it takes in`() throws {
        var bench = ReviewBench()
        func check(_ ending: HoldEnding, shown: Int, notShown: Int) {
            #expect(bench.queue.items.map(\.cause) == [.held(ending)])
            #expect(bench.queue.items.map(\.flowsShown) == [shown])
            #expect(bench.queue.items.map(\.flowsNotShown) == [notShown])
        }
        bench.flows = HoldBench(sight: .noApp)
        bench.end(bench.flows.hold(bench.flows.flow()).ends)
        check(.noApp(.stop), shown: 0, notShown: 1)
        bench.flows = HoldBench()
        bench.flows.clock.advance(seconds: 1)
        bench.hold(more: 2)
        try bench.end(bench.flows.choose(.allowOnce).ends)
        check(.allowedOnce, shown: 2, notShown: 1)
        bench.flows.clock.advance(seconds: 1)
        bench.hold(more: 1)
        bench.end(bench.flows.setSight(.noApp))
        check(.noApp(.stop), shown: 2, notShown: 2)
        #expect(bench.queue.items.map(\.flows) == [4])
    }

    /// The end of an earlier hold can come after a later one's. It does not say what happened last, and its flows still
    /// count, each in the number it is in.
    @Test func `an end that comes late adds the flows the person was asked about and those they were not`() throws {
        var bench = ReviewBench()
        bench.hold(more: 2)
        let prompt = try #require(bench.flows.queue.prompt)
        bench.hold(more: 1)
        let late = try Self.answer(.allowForSession, to: prompt, &bench.flows).ends
        #expect(late.map(\.flowsShown) == [2] && late.map(\.flowsNotShown) == [1])
        bench.flows.clock.advance(seconds: 5)
        bench.hold(more: 4)
        try bench.end(bench.flows.choose(.allowOnce).ends)
        bench.end(late)
        #expect(bench.queue.items.map(\.cause) == [.held(.allowedOnce)])
        #expect(bench.queue.items.map(\.flows) == [7])
        #expect(bench.queue.items.map(\.flowsShown) == [6])
        #expect(bench.queue.items.map(\.flowsNotShown) == [1])
    }

    // MARK: In any stream

    /// Prompts answered a while after they were drawn, in every way, against a list of the test's own: which flows
    /// waited on the holds of the prompt when it was drawn.
    @Test func `each flow an answer ends is counted once, as shown or as not shown`() throws {
        var shown = 0
        var notShown = 0
        for seed in FuzzRun(defaultCount: 30).seeds {
            var random = TableRandom(seed: seed)
            var bench = HoldBench()
            var waits: [ConnectionID: HoldID] = [:]
            for _ in 0 ..< 200 {
                Self.come(&random, &bench, &waits)
                bench.clock.advance(microseconds: Int64(random.below(500_000)))
                bench.look()
                guard random.chance(3), let prompt = bench.queue.prompt else { continue }
                let onScreen = waits.filter { ([prompt.hold] + prompt.alsoWaiting).contains($0.value) }.map(\.key)
                #expect(prompt.drawn.count == onScreen.count, "seed \(seed)")
                #expect(Set(prompt.drawn) == Set(onScreen), "seed \(seed)")
                for _ in 0 ..< random.below(4) {
                    Self.come(&random, &bench, &waits)
                }
                let reply = try Self.answer(random.pick(prompt.choices), to: prompt, &bench)
                #expect(reply.result == .taken, "seed \(seed)")
                for request in reply.left {
                    waits[request.flow.flow] = request.hold
                }
                for end in reply.ends {
                    let seen = end.flows.count { onScreen.contains($0) }
                    #expect(end.flowsShown == seen, "seed \(seed)")
                    #expect(end.flowsNotShown == end.flows.count - seen, "seed \(seed)")
                    shown += end.flowsShown
                    notShown += end.flowsNotShown
                }
            }
        }
        #expect(shown > 1000 && notShown > 25, "\(shown) shown and \(notShown) not")
    }

    private static func come(
        _ random: inout TableRandom,
        _ bench: inout HoldBench,
        _ waits: inout [ConnectionID: HoldID]
    ) {
        if let request = bench.hold(HoldStream.crowded(&random, &bench)).request {
            waits[request.flow.flow] = request.hold
        }
    }
}
