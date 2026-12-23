// SPDX-License-Identifier: Apache-2.0

import Testing

/// The roll-ups against a plain reading of what was written, in made-up stretches of some hours (store.md §15.10).
struct FlowRollUpWorldTests {
    @Test(arguments: 1 ... 200)
    func `every minute and hour reads as the connections stand, before the job and after it`(
        seed: UInt64
    ) async throws {
        var world = try await RollUpWorld(seed: seed)
        for _ in 0 ..< 120 {
            try await world.step()
        }
        try await world.compare("at the end")
        try await world.job()
    }

    /// The worlds are worth playing only if they hold what the rules are about.
    @Test func `the worlds meet every case the rules tell apart`() async throws {
        var met: [String: Int] = [:]
        for seed in 1 ... UInt64(10) {
            var world = try await RollUpWorld(seed: seed)
            for _ in 0 ..< 120 {
                try await world.step()
            }
            met.merge(world.met, uniquingKeysWith: +)
        }
        #expect(met.keys.sorted() == [
            "ended before it was known", "folded at once", "folded for one revised", "left by the job",
            "made again at once", "made again by the job", "revised to it before it was named",
        ], "\(met)")
    }
}
