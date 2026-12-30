// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The time in which a provider was at one of its two limits, its watch on short-lived programs or the most sockets
/// one look reads, as the pipeline stores it: a gap of the process stream that grows under one start, with nothing of
/// it from before an erase (store.md §15.9).
struct FlowCoreWatchLimitTests {
    static let limits = [GapReason.watchLimited, .lookLimited]

    private static let process = MadeProcess(pid: 10)

    private static func bench(limits: FlowLimits = FlowLimits()) -> CoreBench {
        var bench = CoreBench(limits: limits)
        bench.add(process)
        bench.tick()
        bench.subscribe()
        bench.subscribeToSessions()
        return bench
    }

    private static func span(_ from: Double, _ to: Double, _ reason: GapReason) -> ObservationGap? {
        ObservationGap(from: CoreBench.streamTime(from), to: CoreBench.streamTime(to), reason: reason)
    }

    /// What the provider says of itself while the span reaches from one moment to another, in the pipeline's seconds.
    private static func limited(_ from: Double, _ to: Double, _ reason: GapReason) -> FlowSourceStatus {
        FlowSourceStatus(
            state: .looking,
            processesOverLimit: .known(0),
            watchLimited: reason == .watchLimited ? span(from, to, reason) : nil,
            lookLimited: reason == .lookLimited ? span(from, to, reason) : nil
        )
    }

    /// What is stored of such spans, from when to when, in the order they began.
    private static func stored(_ bench: CoreBench, _ reason: GapReason) -> [ClosedRange<Double>] {
        let seconds = { (time: Date) in time.timeIntervalSince(Fixture.time(0)) }
        #expect(bench.sink.gaps.keys.allSatisfy { $0.stream == .processes && $0.source == .sampling })
        return bench.sink.gaps.filter { $0.key.reason == reason }
            .map { seconds($0.key.from) ... seconds($0.value) }.sorted { $0.lowerBound < $1.lowerBound }
    }

    @Test(arguments: limits)
    func `a span that grows keeps one row, and one that does not is handed over once`(reason: GapReason) {
        var bench = Self.bench()
        bench.status = Self.limited(3, 4, reason)
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench, reason) == [3 ... 4])
        bench.status = Self.limited(3, 28, reason)
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench, reason) == [3 ... 28])
        let given = bench.sink.batches.count { !$0.gaps.isEmpty }
        bench.pass(60)
        bench.commit()
        #expect(bench.sink.batches.count { !$0.gaps.isEmpty } == given)
        bench.status = Self.limited(95, 96, reason)
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench, reason) == [3 ... 28, 95 ... 96])
        #expect(bench.sink.gaps.count == 2, "each is stored with its own reason alone")
    }

    /// Which limit it was is kept, though a page tells the two as one time: only one of them leaves programs unread.
    @Test func `the spans of both limits are stored, each with its reason`() {
        var bench = Self.bench()
        bench.status = FlowSourceStatus(
            state: .looking, processesOverLimit: .known(0),
            watchLimited: Self.span(3, 9, .watchLimited), lookLimited: Self.span(3, 12, .lookLimited)
        )
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench, .watchLimited) == [3 ... 9])
        #expect(Self.stored(bench, .lookLimited) == [3 ... 12])
    }

    /// The looks went on, so nothing that they saw is over, or in doubt, because of it.
    @Test(arguments: limits)
    func `a connection open all through it stays open, and one first seen in it is joined as any other`(
        reason: GapReason
    ) {
        var bench = Self.bench()
        let flows = [MadeFlow(1, Self.process), MadeFlow(2, Self.process, at: 20)]
        bench.look(.appeared(flows[0].record()))
        bench.status = Self.limited(5, 40, reason)
        bench.pass(20)
        bench.look(.appeared(flows[1].record()))
        bench.pass(40)
        bench.look()
        bench.commit()
        #expect(Self.stored(bench, reason) == [5 ... 40])
        for flow in flows {
            #expect(bench.row(flow)?.isOpen == true)
            #expect(bench.row(flow)?.attribution.joinFlags == [])
        }
        #expect(bench.readThrough() == 60)
    }

    @Test(arguments: limits)
    func `an erase in the middle leaves what came after it, under a start of its own`(reason: GapReason) {
        var bench = Self.bench()
        bench.status = Self.limited(3, 9, reason)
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
        #expect(Self.stored(bench, reason).isEmpty)
        for end in [35.0, 50] {
            bench.status = Self.limited(3, end, reason)
            bench.pass(15)
            bench.commit()
            #expect(Self.stored(bench, reason) == [15 ... end])
        }
    }

    @Test(arguments: limits)
    func `with no room for it, it is handed over once there is`(reason: GapReason) throws {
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
        bench.status = Self.limited(3, 14, reason)
        bench.pass(20)
        #expect(bench.core.room == 0 && bench.core.lanes[.sampling]?.limited == [:])
        bench.answerStore()
        bench.pass(15)
        bench.commit()
        #expect(Self.stored(bench, reason) == [3 ... 14])
    }
}
