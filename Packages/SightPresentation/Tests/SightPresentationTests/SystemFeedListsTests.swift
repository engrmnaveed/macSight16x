// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// System's lists against the age of the per-process pass they come from (docs/engineering/views.md §10.5): they are
/// "right now" only while the pass is no older than three of the sampler's intervals, read as not reported after that,
/// as a stopped source's value does, and a recent pass that exists is in the first overview. Each test waits for the
/// overviews a pass gives, so a limit ends one that waits for one that never comes.
@Suite(.timeLimit(.minutes(1)))
@MainActor
struct SystemFeedListsTests {
    typealias World = SystemWorld

    /// Whether every list in an overview is known.
    static func listsAreKnown(_ overview: SystemOverview?) -> Bool {
        guard let overview else { return false }
        let lists = [overview.cpu?.users, overview.memory?.users, overview.disk?.users, overview.battery?.users]
        let known = lists.allSatisfy { list in
            if case .known? = list {
                return true
            }
            return false
        }
        if case .known? = overview.topUsers {
            return known
        }
        return false
    }

    /// Whether every list in an overview reads as not reported.
    static func listsAreNotReported(_ overview: SystemOverview?) -> Bool {
        guard let overview else { return false }
        let lists = [overview.cpu?.users, overview.memory?.users, overview.disk?.users, overview.battery?.users]
        return lists.allSatisfy { $0 == .unknown(.notReported) } && overview.topUsers == .unknown(.notReported)
    }

    @Test func `a pass stands for now for three of its sampler's intervals, then the lists read as not reported`() async {
        let world = await SystemFeedTests.shown()
        await world.pass(SystemSnapshots.calmPass(at: World.start))
        for second in 1 ... 6 {
            await world.wakeup(at: TimeInterval(second))
            #expect(Self.listsAreKnown(world.overview), "\(second) s after the pass")
        }
        await world.wakeup(at: 7)
        #expect(Self.listsAreNotReported(world.overview))
        await world.pass(SystemSnapshots.calmPass(at: World.start.addingTimeInterval(7)))
        #expect(Self.listsAreKnown(world.overview))
    }

    /// Shown again 20 seconds later, the last pass is too old to stand for now: the lists wait for the first fresh one.
    @Test func `shown again, the lists wait for the first fresh pass`() async {
        let world = await SystemFeedTests.shown()
        await world.pass(SystemSnapshots.calmPass(at: World.start))
        world.feed.setPage(nil)
        world.clock.set(World.start.addingTimeInterval(20))
        await world.show()
        #expect(world.overview?.now == World.start.addingTimeInterval(20))
        #expect(Self.listsAreNotReported(world.overview))
        await world.pass(SystemSnapshots.calmPass(at: World.start.addingTimeInterval(20)))
        #expect(Self.listsAreKnown(world.overview))
    }

    /// A recent pass that exists when System is shown is in its first overview: none without lists comes before it.
    @Test(arguments: [false, true])
    func `the first overview uses a recent pass that exists`(again: Bool) async {
        let world = await World.make()
        await world.record(from: -60)
        if again {
            await world.show()
            world.feed.setPage(nil)
        }
        await world.processes?.publish(SystemSnapshots.calmPass(at: World.start.addingTimeInterval(-1)))
        let published = world.feed.overviewsPublished
        await world.show()
        #expect(world.feed.overviewsPublished == published + 1)
        #expect(Self.listsAreKnown(world.overview))
    }

    /// A pass dated after the overview's "now", as after the clock is set back, is not used.
    @Test func `a pass dated after now is not shown`() async {
        let world = await World.make()
        await world.record(from: -60)
        await world.processes?.publish(SystemSnapshots.calmPass(at: World.start.addingTimeInterval(30)))
        await world.show()
        #expect(Self.listsAreNotReported(world.overview))
    }
}
