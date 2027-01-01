// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// How System's feed takes a pass of the per-process sampler (docs/engineering/views.md §11.3): into the next wakeup's
/// model, with none of its own, unless it should not wait. Each test gives the feed its passes itself, as it gives it
/// the sampler's updates, so it counts models and never times them.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedMergeTests {
    typealias World = SystemWorld

    /// A pass that began at a second from the start, whose one app used a number of cores, so its lists can be told
    /// from another pass's.
    static func pass(at second: TimeInterval, cores: Double) -> ProcessSnapshot {
        SystemSnapshots.snapshot([[
            SystemSnapshots.process(900, "Cursor", app: SystemSnapshots.app("Cursor"), cpu: .known(cores)),
        ]], at: World.start.addingTimeInterval(second))
    }

    /// The cores the top app of the shown page's table used, on the fixture's twelve; `nil` when the table is unknown.
    static func coresShown(_ world: World) -> Double? {
        guard case let .known(table)? = world.overview?.topUsers ?? world.detail?.topUsers,
              case let .known(share)? = table.rows.first?.cpu else { return nil }
        return (share * 12).rounded()
    }

    static func built(_ world: World) -> Int {
        world.feed.overviewsBuilt + world.feed.detailsBuilt
    }

    /// A world with a page shown, its first pass in its lists.
    static func shown(_ page: SystemRoute = .overview, history: VitalsHistoryHandle.State = .closed) async -> World {
        let world = await World.make(history: history)
        await world.record(from: -3599)
        await world.show(page)
        world.feed.take(pass(at: 0, cores: 1))
        await world.feed.settle()
        return world
    }

    // MARK: - A pass waits for the next wakeup

    /// A minute as the live samplers make it: a wakeup every second and a pass every two, between two wakeups. One
    /// model is built per wakeup, where a pass used to build one of its own, 30 more; and every model has the lists of
    /// the newest pass, so none is shown late.
    @Test(arguments: [SystemRoute.overview, .cpu])
    func `a minute of wakeups and passes builds one model a wakeup, with the newest lists`(page: SystemRoute) async {
        let world = await Self.shown(page)
        let built = Self.built(world)
        var newest = 1.0
        for second in 1 ... 60 {
            await world.wakeup(at: TimeInterval(second))
            #expect(Self.coresShown(world) == newest, "\(second) s")
            if second.isMultiple(of: 2) {
                newest = Double(second)
                world.feed.take(Self.pass(at: TimeInterval(second) + 0.2, cores: newest))
                await world.feed.settle()
            }
        }
        #expect(Self.built(world) == built + 60)
    }

    /// Whatever asks for the next round, it takes the waiting pass with it: here the view's refresh.
    @Test func `a refresh takes a waiting pass`() async {
        let world = await Self.shown()
        world.clock.set(World.start.addingTimeInterval(1))
        world.feed.take(Self.pass(at: 0.7, cores: 5))
        await world.feed.settle()
        #expect(Self.coresShown(world) == 1)
        world.feed.refresh()
        await world.feed.settle()
        #expect(Self.coresShown(world) == 5)
    }

    /// A round that an erase of the hour drops had taken the pass that waited, and shows it to nobody: the round the
    /// erase asks for has it.
    @Test func `a pass taken by a round that an erase drops is in the next one`() async {
        let world = await Self.shown()
        world.clock.set(World.start.addingTimeInterval(1))
        world.feed.take(Self.pass(at: 0.7, cores: 5))
        await world.provider.hold()
        world.feed.refresh()
        await world.provider.waitUntilHeld()
        await world.feed.take(world.provider.eraseHistory())
        await world.provider.release()
        await world.feed.settle()
        #expect(Self.coresShown(world) == 5)
    }

    /// A pass that comes while a wakeup's round reads is not that round's, whose "now" was before it, and is not lost:
    /// it waits for the next wakeup.
    @Test func `a pass that comes during a round waits for the next wakeup`() async {
        let world = await Self.shown()
        let built = Self.built(world)
        await world.provider.hold()
        let updates = await world.provider.record(world.samples(at: 1))
        world.clock.set(World.start.addingTimeInterval(1))
        for update in updates {
            world.feed.take(update)
        }
        await world.provider.waitUntilHeld()
        world.feed.take(Self.pass(at: 1, cores: 7))
        await world.provider.release()
        await world.feed.settle()
        #expect(Self.built(world) == built + 1)
        #expect(Self.coresShown(world) == 1)
        await world.wakeup(at: 2)
        #expect(Self.built(world) == built + 2)
        #expect(Self.coresShown(world) == 7)
    }

    /// The same pass given twice, as the stream gives the newest one again to a new subscriber, asks for nothing.
    @Test func `the same pass again builds nothing`() async {
        let world = await Self.shown()
        let built = Self.built(world)
        for _ in 1 ... 3 {
            world.feed.take(Self.pass(at: 0, cores: 1))
            await world.feed.settle()
        }
        #expect(Self.built(world) == built)
    }

    // MARK: - A pass that should not wait

    @Test(arguments: [SystemRoute.overview, .cpu])
    func `distinct passes with equal times arrive in order`(page: SystemRoute) async {
        let world = await Self.shown(page)
        let built = Self.built(world)
        world.clock.set(World.start.addingTimeInterval(-2))
        world.clock.set(World.start)
        let second = Self.pass(at: 0, cores: 2)
        world.feed.take(second)
        world.feed.take(second)
        await world.feed.settle()
        #expect(Self.built(world) == built)
        world.clock.set(World.start.addingTimeInterval(2))
        world.feed.take(Self.pass(at: 2, cores: 3))
        await world.feed.settle()
        #expect(Self.coresShown(world) == 3)
    }

    @Test(arguments: [SystemRoute.overview, .cpu])
    func `an urgent pass survives a range change while points are held`(page: SystemRoute) async {
        let (world, store) = await SystemFeedStoreTests.world(range: .day, from: -60)
        await world.show(page)
        world.feed.take(Self.pass(at: 0, cores: 1))
        await world.feed.settle()
        await store.hold()
        await world.provider.hold(.points)
        for second in [2.0, 4] {
            world.clock.set(World.start.addingTimeInterval(second))
            world.feed.take(Self.pass(at: second, cores: second))
        }
        await world.provider.waitUntilHeld()
        world.feed.setRange(.week)
        await world.provider.release()
        await world.feed.settle(awaitingHistory: false)
        #expect(world.feed.isReadingStore)
        #expect(Self.coresShown(world) == 4)
        await store.release()
        await world.feed.settle()
    }

    /// A refresh ranked the first waiting pass, but put off publishing it until the store answers. With no
    /// wakeup in between, the next pass must publish even though the lists the refresh made are recent.
    @Test func `a pass ranked but unseen still counts as waiting`() async {
        let (world, store) = await SystemFeedStoreTests.world(range: .day, from: -60)
        await world.show()
        world.feed.take(Self.pass(at: 0, cores: 1))
        await world.feed.settle()
        await store.hold()
        world.clock.set(World.start.addingTimeInterval(2))
        world.feed.take(Self.pass(at: 2, cores: 2))
        world.feed.refresh()
        await world.feed.settle(awaitingHistory: false)
        await store.waitUntilHeld()
        #expect(Self.coresShown(world) == 1)
        world.clock.set(World.start.addingTimeInterval(4))
        world.feed.take(Self.pass(at: 4, cores: 4))
        await world.feed.settle(awaitingHistory: false)
        #expect(Self.coresShown(world) == 4)
        await store.release()
        await world.feed.settle()
    }

    /// The first pass, and one that comes once the last is too old to stand for now, are published at once: the lists
    /// draw skeleton rows until then.
    @Test func `a pass is published at once while no list stands for now`() async {
        let world = await World.make()
        await world.record(from: -60)
        await world.show()
        let built = Self.built(world)
        world.feed.take(Self.pass(at: 0, cores: 1))
        await world.feed.settle()
        #expect(Self.built(world) == built + 1)
        #expect(Self.coresShown(world) == 1)
        world.clock.set(World.start.addingTimeInterval(6.5))
        world.feed.take(Self.pass(at: 6.4, cores: 2))
        await world.feed.settle()
        #expect(Self.built(world) == built + 2)
        #expect(Self.coresShown(world) == 2)
    }

    /// With no source that is read every second able to read, no wakeup is coming: each pass is published at once.
    @Test func `a pass is published at once when no wakeup is coming`() async {
        var table = SystemTable.laptop
        for source in SystemRoute.overview.wakeupSources {
            table[source] = .unavailable(.interfaceMissing)
        }
        table[CPUFacts.source] = nil
        let world = await World.make(table: table)
        await world.show()
        let built = Self.built(world)
        for second in stride(from: 0.0, through: 6, by: 2) {
            world.clock.set(World.start.addingTimeInterval(second))
            world.feed.take(Self.pass(at: second, cores: second))
            await world.feed.settle()
            #expect(Self.built(world) == built + 1 + Int(second / 2), "\(second) s")
        }
    }

    /// The sampler stalled while the per-process sampler goes on: a pass waits for a wakeup only until the next pass,
    /// so the lists keep moving, at most one pass behind, and never read as not reported.
    @Test func `with the sampler stalled, a pass waits no longer than until the next`() async {
        let world = await Self.shown()
        var shown: [Double?] = []
        for second in stride(from: 2.0, through: 12, by: 2) {
            world.clock.set(World.start.addingTimeInterval(second))
            world.feed.take(Self.pass(at: second, cores: second))
            await world.feed.settle()
            shown.append(Self.coresShown(world))
        }
        #expect(shown == [1, 4, 4, 8, 8, 12])
    }
}
