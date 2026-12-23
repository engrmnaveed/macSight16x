// SPDX-License-Identifier: Apache-2.0

import SightNet
@testable import SightPolicy
import Testing

/// Seeded streams in which every held flow is followed to its verdict (policy-engine §6).
@Suite("Hold queue: every flow's verdict")
struct HoldVerdictStreamTests {
    /// Every held flow the test knows of, and when it was paused.
    private struct Ledger {
        let seed: UInt64
        private var held = 0
        private var waiting: [ConnectionID: Int64] = [:]
        private var joined = 0

        init(seed: UInt64) {
            self.seed = seed
        }

        /// The flow that has waited the longest.
        var oldest: ConnectionID? {
            waiting.min { $0.value < $1.value }?.key
        }

        mutating func add(_ flow: HeldFlow, _ admission: HoldAdmission) {
            if admission.request != nil || admission.outcome == .endedAtOnce {
                waiting[flow.flow] = flow.paused.steady
                held += 1
            }
            settle(admission.ends)
        }

        mutating func close(_ flow: ConnectionID, _ ends: [HoldEnd]) {
            settle(ends)
            waiting[flow] = nil
        }

        /// Takes off the flows of holds that ended, those an Allow once ended by an answer that named `named`.
        mutating func settle(_ ends: [HoldEnd], named: [ConnectionID] = []) {
            for end in ends {
                joined += end.joined
                for flow in end.flows {
                    let paused = waiting.removeValue(forKey: flow)
                    #expect(paused != nil, "seed \(seed): a second verdict, or one for no held flow")
                    #expect(end.ended.steady - (paused ?? 0) <= 60_000_000, "seed \(seed)")
                    #expect(end.ending != .allowedOnce || named.contains(flow), "seed \(seed)")
                }
            }
        }

        mutating func settle(_ reply: HoldReply, named: [ConnectionID]) {
            settle(reply.ends, named: named)
            #expect(reply.left.allSatisfy { !named.contains($0.flow.flow) }, "seed \(seed)")
            #expect(reply.left.allSatisfy { waiting[$0.flow.flow] != nil }, "seed \(seed)")
        }

        func check() {
            #expect(waiting.isEmpty, "seed \(seed): a held flow with no verdict")
            #expect(joined == held, "seed \(seed): a flow counted twice, or on no hold")
        }
    }

    /// The prompt an answer is given on is one drawn a while ago, or a part of it.
    @Test func `every held flow gets one verdict in its time, and none by an Allow once that did not name it`() {
        var left = 0
        for seed in FuzzRun(defaultCount: 40).seeds {
            var random = TableRandom(seed: seed)
            var bench = HoldBench()
            var ledger = Ledger(seed: seed)
            var drawn: HoldPrompt?
            for _ in 0 ..< 300 {
                let flow = HoldStream.crowded(&random, &bench)
                ledger.add(flow, bench.hold(flow))
                bench.clock.advance(microseconds: 1 + Int64(random.below(1_500_000)))
                if random.chance(3) {
                    drawn = bench.queue.prompt
                }
                if random.chance(10), let closed = ledger.oldest {
                    ledger.close(closed, bench.queue.flowClosed(closed, at: bench.clock.now))
                }
                if random.chance(20) {
                    ledger.settle(bench.setSight(random.pick(PromptSight.allCases)))
                }
                if random.chance(6), let prompt = drawn {
                    let named = random.chance(2) ? prompt.flows : prompt.flows.filter { _ in random.chance(2) }
                    let reply = bench.answer(prompt.hold, .allowOnce(named))
                    ledger.settle(reply, named: named)
                    left += reply.left.count
                }
            }
            bench.clock.advance(seconds: 60)
            ledger.settle(bench.look())
            ledger.check()
        }
        #expect(left > 100, "\(left) flows left waiting")
    }
}
