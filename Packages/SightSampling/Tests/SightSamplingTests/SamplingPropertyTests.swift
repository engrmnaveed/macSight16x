// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling
import Testing

/// Generated worlds driven through the scheduler and the pass, look by look. Each world is drawn from a seed, which
/// every failure names, so a failing world can be made again.
@Suite("Sampling on generated worlds", .hangCeiling)
struct SamplingPropertyTests {
    static let seeds: Range<UInt64> = 0 ..< 200
    static let worlds = makeWorlds(seeds) { SampledWorld(seed: $0) }

    @Test func `every look of every world keeps both stream contracts`() async throws {
        let broken = try #require(await value(of: Self.worlds)).compactMap { world in
            world.violations.first.map { "seed \(world.seed): \($0)" }
        }
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `a subscriber that joins between two looks gets an opening that keeps both contracts`() async throws {
        let broken = try #require(await value(of: Self.worlds)).flatMap(\.lateSubscribers)
        #expect(broken.isEmpty, "\(broken.prefix(5))")
    }

    @Test func `every look equals the plain rules: events, counts and what is held`() async throws {
        let mismatches = try #require(await value(of: Self.worlds)).flatMap(\.mismatches)
        #expect(mismatches.isEmpty, "\(mismatches.count): \(mismatches.prefix(5))")
    }

    @Test func `no fact appears that the world did not hold`() async throws {
        let madeUp = try #require(await value(of: Self.worlds)).flatMap(\.madeUp)
        #expect(madeUp.isEmpty, "\(madeUp.prefix(5))")
    }

    @Test func `the worlds reach every hard case, and the counts are printed`() async throws {
        let worlds = try #require(await value(of: Self.worlds))
        var reached: [String: Int] = [:]
        for world in worlds {
            for name in world.cases {
                reached[name, default: 0] += 1
            }
        }
        let needed = [
            "pid reused", "program replaced", "parent exits before its children", "exits while the look reads it",
            "process could not be read", "sockets could not be read", "connection ended between looks",
            "look overran", "a look hit a cap", "attention changed the interval", "records over the limit",
            "admitted after waiting", "wall clock set back", "wall clock set forward", "process list failed",
            "woke late", "switched off and on", "socket shared after a fork", "inbound connection reported",
            "gap: fellBehind", "gap: notRunning", "gap: sourceFailed", "gap: switchedOff",
            "a subscriber joined between looks", "a reading says gone, the process lives on",
            "read alive after its exit", "a signature read for the program before an exec",
            "an owner could not be read", "a process left the person's scope",
            "a path kept that a look was not given", "a path not kept for another program of the same short name",
            "a shared socket handed on to another holder", "a connection kept for a holder that could not be read",
            "attention changed on waking",
            "attention changed during a look",
            "attention changed right after an overrun", "attention changed while the look is awaited",
            "the timer fired late", "late for its slot, not for the look before",
            "a timer fired before the look was due", "attention changed after the slot, before the look",
            "the timer fired late, within the tolerance",
            "on time after a speed-up, longer than its interval after the look before",
            "a connection no longer sighted", "a connection sighted again", "a connection ended while not sighted",
            "programs went unread twice, more than a minute apart", "a gap after a look at its cap",
            "a look right after one at its cap",
        ]
        for name in needed {
            #expect(reached[name, default: 0] >= 5, "\(name): \(reached[name, default: 0]) of \(Self.seeds.count)")
        }
        let looks = worlds.map(\.looks).reduce(0, +)
        print("Sampling worlds: \(Self.seeds.count), looks: \(looks). Worlds reaching each case:")
        for (name, count) in reached.sorted(by: { $0.key < $1.key }) {
            print("  \(name): \(count)")
        }
    }
}
