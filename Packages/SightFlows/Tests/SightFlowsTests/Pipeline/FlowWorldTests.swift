// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import Synchronization
import Testing

/// Two hundred made-up whiles, each from its seed: whatever comes in whatever order, the store ends with what the
/// providers said, and a browser's far end was never handed to it (store.md §15.9).
struct FlowWorldTests {
    static let seeds: Range<UInt64> = 0 ..< 200

    @Test(arguments: seeds) func `the store ends with what was told, whatever happens`(seed: UInt64) throws {
        var world = FlowWorld(seed: seed)
        world.run()
        if seed.isMultiple(of: 3) {
            world.quit()
            try world.checkStore(isSettled: false)
        } else {
            world.settle()
            try world.checkStore(isSettled: true)
        }
    }

    /// The worlds are worth something only if what may go wrong did.
    @Test func `between them the worlds have everything happen, many times`() {
        var happened: [FlowWorld.Event: Int] = [:]
        var counts = FlowCounts()
        for seed in Self.seeds.prefix(60) {
            var world = FlowWorld(seed: seed)
            world.run()
            happened.merge(world.happened, uniquingKeysWith: +)
            counts.farEndsKept.inSession += world.bench.core.counts.farEndsKept.inSession
            counts.farEndsKept.bySignature += world.bench.core.counts.farEndsKept.bySignature
            counts.farEndsKept.byPath += world.bench.core.counts.farEndsKept.byPath
            counts.farEndsNotKept.browser += world.bench.core.counts.farEndsNotKept.browser
            counts.farEndsNotKept.timeLimit += world.bench.core.counts.farEndsNotKept.timeLimit
            counts.farEndsNotKept.roomLimit += world.bench.core.counts.farEndsNotKept.roomLimit
            counts.farEndsNotKept.noProcess += world.bench.core.counts.farEndsNotKept.noProcess
            counts.revisions += world.bench.core.counts.revisions
            counts.farEndsTakenBack.beforeStored += world.bench.core.counts.farEndsTakenBack.beforeStored
            counts.farEndsTakenBack.afterStored += world.bench.core.counts.farEndsTakenBack.afterStored
            counts.farEndsUnsettled.unsigned += world.bench.core.counts.farEndsUnsettled.unsigned
            counts.farEndsChanged += world.bench.core.counts.farEndsChanged
            counts.writesFailed += world.bench.core.counts.writesFailed
        }
        #expect(FlowWorld.Event.allCases.allSatisfy { happened[$0, default: 0] > 5 }, "\(happened)")
        let numbers = [
            counts.farEndsKept.inSession, counts.farEndsKept.bySignature, counts.farEndsKept.byPath,
            counts.farEndsNotKept.browser, counts.farEndsNotKept.timeLimit, counts.farEndsNotKept.roomLimit,
            counts.farEndsNotKept.noProcess, counts.revisions, counts.farEndsChanged, counts.writesFailed,
            counts.farEndsTakenBack.beforeStored, counts.farEndsTakenBack.afterStored, counts.farEndsUnsettled.unsigned,
        ]
        #expect(numbers.allSatisfy { $0 > 5 }, "\(counts)")
    }
}
