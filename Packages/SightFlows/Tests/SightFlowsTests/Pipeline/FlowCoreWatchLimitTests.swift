// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The time in which a provider's watch on short-lived programs was at its limit, as the pipeline stores it: a gap of
/// the process stream that grows under one start, with nothing of it from before an erase (store.md §15.9).
struct FlowCoreWatchLimitTests {
    private static let process = MadeProcess(pid: 10)

    private static func bench(limits: FlowLimits = FlowLimits()) -> CoreBench {
        var bench = CoreBench(limits: limits)
        bench.add(process)
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        return bench
    }

    /// What the provider says of itself while the span reaches from one moment to another, in the pipeline's seconds.
    private static func limited(_ from: Double, _ to: Double) -> FlowSourceStatus {
        FlowSourceStatus(
            state: .looking,
            processesOverLimit: .known(0),
            watchLimited: ObservationGap(
                from: CoreBench.streamTime(from), to: CoreBench.streamTime(to), reason: .watchLimited
            )
        )
    }

    /// What is stored of such spans, from when to when, in the order they began.
    private static func stored(_ bench: CoreBench) -> [ClosedRange<Double>] {
        let seconds = { (time: Date) in time.timeIntervalSince(Fixture.time(0)) }
        #expect(bench.sink.gaps.keys.allSatisfy { $0.stream == .processes && $0.source == .sampling })
        return bench.sink.gaps.filter { $0.key.reason == .watchLimited }
            .map { seconds($0.key.from) ... seconds($0.value) }.sorted { $0.lowerBound < $1.lowerBound }
    }

    @Test func `a span that grows keeps one row, and one that does not is handed over once`() {
        var bench = Self.bench()
        bench.status = Self.limited(3, 4)
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench) == [3 ... 4])
        bench.status = Self.limited(3, 28)
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench) == [3 ... 28])
        let given = bench.sink.batches.count { !$0.gaps.isEmpty }
        bench.pass(60)
        bench.commit()
        #expect(bench.sink.batches.count { !$0.gaps.isEmpty } == given)
        bench.status = Self.limited(95, 96)
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench) == [3 ... 28, 95 ... 96])
    }

    /// The looks went on, so nothing that they saw is over, or in doubt, because of it.
    @Test func `a connection open all through it stays open, and one first seen in it is joined as any other`() {
        var bench = Self.bench()
        let flows = [MadeFlow(1, Self.process), MadeFlow(2, Self.process, at: 20)]
        bench.look(.appeared(flows[0].record()))
        bench.status = Self.limited(5, 40)
        bench.pass(20)
        bench.look(.appeared(flows[1].record()))
        bench.pass(40)
        bench.look()
        bench.commit()
        #expect(Self.stored(bench) == [5 ... 40])
        for flow in flows {
            #expect(bench.row(flow)?.isOpen == true)
            #expect(bench.row(flow)?.attribution.joinFlags == [])
        }
        #expect(bench.readThrough() == 60)
    }

    @Test func `an erase in the middle leaves what came after it, under a start of its own`() {
        var bench = Self.bench()
        bench.status = Self.limited(3, 9)
        bench.pass(15)
        bench.commit()
        bench.core.streamEnded(.sampling)
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        bench.pass(1)
        bench.subscribe()
        bench.subscribeToSessions()
        // It was over before the erase, and then goes on.
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench).isEmpty)
        for end in [35.0, 50] {
            bench.status = Self.limited(3, end)
            bench.pass(15)
            bench.commit()
            #expect(Self.stored(bench) == [15 ... end])
        }
    }

    @Test func `with no room for it, it is handed over once there is`() throws {
        var bench = Self.bench(limits: FlowLimits(queue: 4))
        bench.pass(1)
        bench.commit()
        bench.storeAnswers = false
        for start in 0 ..< 4 {
            let gap = try #require(ObservationGap(
                from: CoreBench.streamTime(Double(start) / 10), to: CoreBench.streamTime(1), reason: .fellBehind
            ))
            bench.tell(.gap(gap))
        }
        bench.status = Self.limited(3, 14)
        bench.pass(20)
        #expect(bench.core.room == 0 && bench.core.lanes[.sampling]?.watchLimited == nil)
        bench.answerStore()
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench) == [3 ... 14])
    }
}
