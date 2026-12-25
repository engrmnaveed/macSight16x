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
        var stored: [WorldProcess.Kind: Int] = [:]
        var kept: [WorldProcess.Kind: Int] = [:]
        var takenBack = 0
        for seed in Self.seeds.prefix(60) {
            var world = FlowWorld(seed: seed)
            world.run()
            takenBack += world.sessions.takenBack
            happened.merge(world.happened, uniquingKeysWith: +)
            for facts in world.bench.sink.rows.values.map(\.facts) {
                guard let kind = facts.process.value.flatMap({ world.processes[$0]?.kind }) else { continue }
                stored[kind, default: 0] += 1
                kept[kind, default: 0] += facts.isFarEndNotKept ? 0 : 1
            }
            counts.farEndsKept.inSession += world.bench.core.counts.farEndsKept.inSession
            counts.farEndsKept.bySignature += world.bench.core.counts.farEndsKept.bySignature
            counts.farEndsKept.byPath += world.bench.core.counts.farEndsKept.byPath
            counts.farEndsNotKept.browser += world.bench.core.counts.farEndsNotKept.browser
            counts.farEndsNotKept.timeLimit += world.bench.core.counts.farEndsNotKept.timeLimit
            counts.farEndsNotKept.roomLimit += world.bench.core.counts.farEndsNotKept.roomLimit
            counts.farEndsNotKept.noProcess += world.bench.core.counts.farEndsNotKept.noProcess
            counts.farEndsNotKept.rootNotKnown += world.bench.core.counts.farEndsNotKept.rootNotKnown
            counts.farEndsNotKept.sessionMayBeLost += world.bench.core.counts.farEndsNotKept.sessionMayBeLost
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
            counts.farEndsNotKept.rootNotKnown, counts.farEndsNotKept.sessionMayBeLost,
        ]
        #expect(numbers.allSatisfy { $0 > 5 }, "\(counts)")
        #expect(takenBack > 20, "sessions that turned out to be another login's: \(takenBack)")
        for kind in WorldProcess.Kind.allCases {
            let mayKeep = !WorldProcess(kind, 1).isBrowser && kind != .unknownAgents
            #expect(stored[kind, default: 0] > 20, "\(kind)")
            #expect(mayKeep ? kept[kind, default: 0] > 5 : kept[kind] == 0, "\(kind)")
        }
    }
}
