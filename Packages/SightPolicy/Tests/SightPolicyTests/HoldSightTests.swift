// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What becomes of a hold while its prompt cannot be seen: it waits to its cap, and ends as one nobody was asked about
/// (policy-engine §6).
@Suite("Hold queue: whether the prompt can be seen")
struct HoldSightTests {
    @Test(arguments: HoldQueueLimitTests.reasons)
    func `a hold out of sight ends at its cap with nobody asked`(
        _ reason: (code: ReasonCode, isAskedFor: Bool)
    ) throws {
        var bench = HoldBench()
        let paused = bench.clock.now
        bench.hold(bench.flow(Holder.signedApp, reason: reason.code))
        // Ten seconds on the prompt, and then the displays sleep.
        bench.clock.advance(seconds: 10)
        #expect(bench.setSight(.outOfSight).isEmpty)
        let expected: PolicySettings.TimeoutVerdict = reason.isAskedFor ? .stop : .pass
        #expect(bench.queue.prompt?.deadline == paused.steady + 60_000_000)
        #expect(bench.queue.nextDeadline == paused.steady + 60_000_000)
        #expect(bench.queue.prompt?.onTimeout == expected)
        bench.clock.advance(microseconds: 49_999_999)
        #expect(bench.look().isEmpty)
        bench.clock.advance(microseconds: 1)
        let end = try #require(bench.look().first)
        #expect(end.ending == .timedOut(expected))
        #expect(!end.wasShown)
        #expect(end.ended == paused.moved(toSteady: paused.steady + 60_000_000))
    }

    @Test func `a hold that comes while the prompt is out of sight waits too, and is asked about by nobody`() throws {
        var bench = HoldBench(sight: .outOfSight)
        let hold = try bench.wait(bench.flow())
        #expect(bench.queue.prompt?.hold == hold)
        bench.clock.advance(seconds: 60)
        let end = try #require(bench.look().first)
        #expect(end.ending == .timedOut(.stop))
        #expect(!end.wasShown)
    }

    /// All three wait side by side, and none of them behind a countdown nobody could see.
    @Test func `holds that come together while the person is away end together, at their caps`() throws {
        var bench = HoldBench(sight: .outOfSight)
        var holds: [HoldID] = []
        for name in ["a.example", "b.example", "c.example"] {
            try holds.append(bench.wait(bench.flow(to: Fixture.named(name))))
        }
        bench.clock.advance(seconds: 60)
        let ends = bench.look()
        #expect(ends.map(\.hold) == holds)
        #expect(ends.allSatisfy { !$0.wasShown })
    }

    // MARK: Back in sight

    @Test func `the countdown starts over when the prompt is back in sight`() {
        var bench = HoldBench()
        bench.hold(bench.flow())
        bench.clock.advance(seconds: 20)
        bench.setSight(.outOfSight)
        bench.clock.advance(seconds: 5)
        bench.setSight(.inSight)
        #expect(bench.queue.prompt?.deadline == bench.clock.now.steady + 30_000_000)
        bench.clock.advance(microseconds: 29_999_999)
        #expect(bench.look().isEmpty)
        bench.clock.advance(microseconds: 1)
        #expect(bench.look().map(\.wasShown) == [true])
    }

    /// Back at 30 seconds a whole countdown fits the cap to the microsecond; a moment later it does not.
    @Test(arguments: [0, 1])
    func `a hold back in sight too late for a whole countdown was not asked about`(_ late: Int64) throws {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.signedApp, reason: .rule))
        bench.setSight(.outOfSight)
        bench.clock.advance(microseconds: 30_000_000 + late)
        bench.setSight(.inSight)
        #expect(bench.queue.prompt?.deadline == ManualClock.start + 60_000_000)
        #expect(bench.queue.prompt?.onTimeout == (late == 0 ? .pass : .stop))
        bench.clock.advance(seconds: 30)
        let end = try #require(bench.look().first)
        #expect(end.wasShown == (late == 0))
        #expect(end.ending == .timedOut(late == 0 ? .pass : .stop))
    }

    @Test func `being told again that the prompt is in sight moves nothing`() {
        var bench = HoldBench()
        bench.hold(bench.flow())
        bench.clock.advance(seconds: 20)
        let before = bench.queue
        #expect(bench.setSight(.inSight).isEmpty)
        #expect(bench.queue == before)
    }

    @Test func `only the hold the prompt names starts its countdown when it is back in sight`() throws {
        var bench = HoldBench(sight: .outOfSight)
        let first = try bench.wait(bench.flow(to: Fixture.named("a.example")))
        let second = try bench.wait(bench.flow(to: Fixture.named("b.example")))
        bench.clock.advance(seconds: 10)
        bench.setSight(.inSight)
        #expect(bench.queue.prompt?.hold == first)
        bench.clock.advance(seconds: 30)
        #expect(bench.look().map(\.hold) == [first])
        #expect(bench.queue.prompt?.hold == second)
        // Shown at 40 seconds, so 20 are left of its 60.
        bench.clock.advance(seconds: 20)
        #expect(bench.look().map(\.wasShown) == [false])
    }

    // MARK: Everything else goes on

    @Test func `an answer is taken while the prompt is out of sight, and the person gave it`() throws {
        for choice in HoldChoice.allCases {
            var bench = HoldBench()
            bench.hold(bench.flow())
            bench.setSight(.outOfSight)
            let reply = try bench.choose(choice)
            #expect(reply.result == .taken)
            #expect(reply.ends.map(\.wasShown) == [true])
        }
    }

    @Test func `a hold that was due ends by what was so then, and not by the news`() throws {
        var bench = HoldBench()
        bench.hold(bench.flow(Holder.signedApp, reason: .rule))
        bench.clock.advance(seconds: 31)
        let end = try #require(bench.setSight(.outOfSight).first)
        #expect(end.ending == .timedOut(.pass))
        #expect(end.wasShown)
    }

    /// Both ended before the prompt was back, and the first of them ending did not bring the second on a prompt that
    /// could be seen.
    @Test func `holds that were due while the prompt was out of sight ended with nobody asked, before it was back`() {
        var bench = HoldBench(sight: .outOfSight)
        bench.hold(bench.flow(Holder.signedApp, reason: .rule))
        bench.clock.advance(seconds: 35)
        bench.hold(bench.flow(Holder.signedApp, to: Fixture.named("other.example"), reason: .rule))
        bench.clock.advance(seconds: 65)
        let ends = bench.setSight(.inSight)
        #expect(ends.map(\.ending) == [.timedOut(.stop), .timedOut(.stop)])
        #expect(ends.map(\.wasShown) == [false, false])
    }

    @Test func `the app going away ends what waits out of sight`() throws {
        var bench = HoldBench(sight: .outOfSight)
        let hold = try bench.wait(bench.flow())
        bench.clock.advance(seconds: 3)
        let ends = bench.setSight(.noApp)
        #expect(ends.map(\.hold) == [hold])
        #expect(ends.map(\.ending) == [.noApp(.stop)])
        #expect(ends.map(\.wasShown) == [false])
        #expect(ends.map(\.ended) == [bench.clock.now])
    }

    // MARK: Streams

    /// A queue with bookkeeping of the test's own beside it: which hold the prompt has named in sight, and since when.
    private struct Watched {
        var bench = HoldBench()
        var sight = PromptSight.inSight
        /// The first flow of every hold.
        var first: [HoldID: HeldFlow] = [:]
        var asked = 0
        var unasked = 0
        private var named: (hold: HoldID, since: Int64)?

        /// Checks each hold that timed out against the bookkeeping, and then notes what the prompt names now.
        mutating func note(_ ends: [HoldEnd], _ seed: UInt64) {
            for end in ends {
                guard case let .timedOut(verdict) = end.ending, let first = first[end.hold] else { continue }
                let since = named?.hold == end.hold ? named?.since : nil
                let wasAsked = since.map { end.ended.steady - $0 >= 30_000_000 } ?? false
                #expect(end.wasShown == wasAsked, "seed \(seed)")
                var stops = !wasAsked && [.rule, .alwaysAsk, .outerSession].contains(first.reason)
                if case .session = first.key.actor {
                    stops = true
                }
                #expect(verdict == (stops ? .stop : .pass), "seed \(seed)")
                asked += wasAsked ? 1 : 0
                unasked += wasAsked ? 0 : 1
            }
            let hold = sight == .inSight ? bench.queue.prompt?.hold : nil
            if hold != named?.hold {
                named = hold.map { ($0, bench.clock.now.steady) }
            }
        }

        /// Lets time go by, and looks at every deadline, so that no change of the prompt is missed.
        mutating func pass(microseconds: Int64, _ seed: UInt64) {
            let until = bench.clock.now.steady + microseconds
            while let due = bench.queue.nextDeadline, due <= until {
                bench.clock.advance(microseconds: due - bench.clock.now.steady)
                note(bench.look(), seed)
            }
            bench.clock.advance(microseconds: until - bench.clock.now.steady)
            note(bench.look(), seed)
        }
    }

    @Test func `a hold that timed out was asked about if it was named in sight for one whole countdown`() {
        var asked = 0
        var unasked = 0
        for seed in FuzzRun(defaultCount: 40).seeds {
            var random = TableRandom(seed: seed)
            var watched = Watched()
            for _ in 0 ..< 400 {
                let flow = HoldStream.flow(&random, &watched.bench)
                let admission = watched.bench.hold(flow)
                if let hold = admission.request?.hold, watched.first[hold] == nil {
                    watched.first[hold] = flow
                }
                watched.note(admission.ends, seed)
                if random.chance(12) {
                    let sight = random.pick([PromptSight.inSight, .inSight, .inSight, .outOfSight, .outOfSight, .noApp])
                    watched.sight = sight
                    watched.note(watched.bench.setSight(sight), seed)
                }
                if random.chance(20), let prompt = watched.bench.queue.prompt {
                    let answer = random.chance(2) ? .keepStopped : HoldResolution.Answer.allowOnce(prompt.flows)
                    watched.note(watched.bench.answer(prompt.hold, answer).ends, seed)
                }
                watched.pass(microseconds: Int64(random.below(8_000_000)), seed)
            }
            asked += watched.asked
            unasked += watched.unasked
        }
        #expect(min(asked, unasked) > 100, "\(asked) asked about, \(unasked) not")
    }
}
