// SPDX-License-Identifier: Apache-2.0

@testable import SightFlows
import Testing

/// Two hundred made-up whiles through the real session engine and the real pipeline: for a session that a browser
/// started nothing says where it connected, and every other session keeps it (store.md §15.9).
struct SeamWorldTests {
    static let seeds: Range<UInt64> = 0 ..< 200

    @Test(arguments: seeds) func `where a browser's session connects is not stored`(seed: UInt64) throws {
        var world = try SeamWorld(seed: seed)
        try world.run()
        try world.settle()
        #expect(world.keepsItsContracts, "seed \(seed): \(world.violations)")
        #expect(world.bench.sink.refusals.isEmpty, "seed \(seed)")
        let counts = world.bench.core.counts
        #expect(counts.changesRefused + counts.recordsRefused == 0, "seed \(seed)")
        let stored = world.stored()
        for id in stored.kept {
            Issue.record("kept: \(world.story(of: id))")
        }
        for id in stored.lost where world.hasRoom || !world.saysItMayBeWrong(id) {
            Issue.record("lost: \(world.story(of: id))")
        }
        if world.hasRoom {
            for id in stored.honestLost {
                Issue.record("honest: \(world.story(of: id))")
            }
            #expect(counts.farEndsNotKept.rootNotKnown == 0, "seed \(seed)")
        }
    }

    /// The worlds are worth something only if what may go wrong did.
    @Test func `between them the worlds have all that makes it hard`() throws {
        var (browsers, honest, honestKept, lost, untold) = (0, 0, 0, 0, 0)
        var (before, takenBack, changes, resyncs) = (0, 0, 0, 0)
        for seed in Self.seeds.prefix(40) {
            var world = try SeamWorld(seed: seed)
            try world.run()
            try world.settle()
            let stored = world.stored()
            browsers += stored.browsers
            honest += stored.honest
            honestKept += stored.honest - stored.honestNotKept.count
            lost += stored.lost.count
            untold += stored.untold.count
            before += world.storedBeforeKnown
            takenBack += world.bench.core.counts.farEndsTakenBack.afterStored
            changes += world.changes
            resyncs += world.resyncs
        }
        #expect(browsers > 2000)
        #expect(honest > 2000)
        #expect(honestKept * 5 > honest * 4, "\(honestKept) of \(honest)")
        // An engine with hardly any memory loses some, and never one with the memory it has in the app.
        #expect(lost > 50)
        #expect(untold > 10)
        #expect(before > 100)
        #expect(takenBack > 30, "\(takenBack)")
        #expect(changes > 20)
        #expect(resyncs > 40)
    }
}
