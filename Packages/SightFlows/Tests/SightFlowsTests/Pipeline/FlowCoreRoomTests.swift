// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightFlows
import SightNet
import Testing

/// When there is no room for more: the reading waits, and nothing is dropped (store.md §15.9).
struct FlowCoreRoomTests {
    private static let process = MadeProcess(pid: 10)

    /// An opening larger than the queue is applied as the store takes it, and nothing more is read meanwhile.
    @Test func `an opening that does not fit waits for the store, and the provider with it`() {
        var bench = CoreBench(limits: FlowLimits(held: 50, queue: 100, batch: 20))
        let process = MadeProcess(pid: 10, knownAt: nil)
        bench.add(process)
        bench.tick()
        bench.storeAnswers = false
        let flows = (1 ... 300).map { MadeFlow($0, process) }
        bench.subscribe(.sampling, flows.map { $0.record() })
        #expect(!bench.core.canRead(.sampling))
        bench.answerStore()
        #expect(bench.core.waiting.count == 50)
        #expect(!bench.core.canRead(.sampling))
        // Nothing is ever known of the process, so each fifty wait their fifteen seconds; none loses its place to
        // another.
        bench.pass(89)
        #expect(!bench.core.canRead(.sampling))
        #expect(bench.readThrough() == 0)
        bench.pass(1)
        bench.commit()
        #expect(bench.core.canRead(.sampling))
        #expect(bench.sink.rows.count == 300)
        #expect(bench.core.counts.farEndsNotKept.timeLimit == 300)
        #expect(bench.core.counts.farEndsNotKept.roomLimit == 0)
        #expect(bench.sink.refusals.isEmpty)
    }

    /// The store takes nothing while a provider's stream ends and is opened again and again. Each opening is read only
    /// once the one before it was applied, so what they say does not pile up.
    @Test func `openings that follow each other wait for one another`() {
        var bench = CoreBench(limits: FlowLimits(held: 5, queue: 20, batch: 4))
        bench.add(Self.process)
        bench.tick()
        bench.subscribe()
        bench.storeAnswers = false
        let flows = (1 ... 30).map { MadeFlow($0, Self.process) }
        var most = 0
        var read = 0
        for _ in 1 ... 20 {
            bench.core.streamEnded(.sampling)
            bench.pass(1)
            bench.begin()
            if bench.core.canRead(.sampling) {
                read += 1
                bench.subscribe(.sampling, flows.map { $0.record(lastSeen: bench.now) })
            }
            most = max(most, bench.core.effects.count)
        }
        #expect(read == 1)
        #expect(most <= flows.count + 2, "its records, its gap and its end")
        bench.answerStore()
        bench.pass(120)
        #expect(bench.core.canRead(.sampling))
        #expect(bench.core.effects.isEmpty)
        #expect(bench.sink.refusals.isEmpty)
    }

    @Test func `a stream is not read while the queue has no room for another connection`() {
        var bench = CoreBench(limits: FlowLimits(queue: 10, batch: 100))
        bench.add(Self.process)
        bench.tick()
        bench.subscribe()
        for number in 1 ... 5 {
            #expect(bench.core.canRead(.sampling))
            bench.send(.appeared(MadeFlow(number, Self.process).record()))
        }
        #expect(!bench.core.canRead(.sampling))
        bench.pass(1)
        #expect(bench.core.queue.items.count == 5)
        #expect(bench.core.canRead(.sampling))
    }

    @Test func `no more connections are handed over than a provider may have open`() {
        var bench = CoreBench()
        bench.add(Self.process)
        bench.tick()
        let limit = ProviderStream.openRecordLimit
        bench.subscribe(.sampling, (1 ... limit).map { MadeFlow($0, Self.process).record() })
        // The held are at most half of them, so the opening is applied in parts.
        bench.pass(60)
        #expect(bench.core.open.count(of: .sampling) == limit)
        bench.send(.appeared(MadeFlow(limit + 1, Self.process, at: 60).record()))
        bench.pass(1)
        #expect(bench.core.open.count(of: .sampling) == limit)
        #expect(bench.core.counts.recordsRefused == 1)
    }
}
