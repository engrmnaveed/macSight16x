// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What System's feed does on a move between the overview and the CPU detail (docs/engineering/views.md §11.3): the
/// page left is let go at once, the page come to is built from its own lines, and nothing begun for the page left
/// reaches the page come to, whatever it was waiting on. Each guard that makes this hold has a test here that fails
/// without it. A test that waits for something to happen has a limit, so one waiting for what never comes fails.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedMoveTests {
    typealias World = SystemWorld
    static let base = History.base

    // MARK: - The page left is let go

    /// The window draws the page its route names before it tells the feed, so the page come to must have no model of
    /// its own left from before: the page left lets its model go as the person leaves it, in the same turn, and the
    /// page come back to waits for its first new one.
    @Test func `on a move the page left lets its model go at once`() async {
        let world = await SystemFeedTests.shown()
        #expect(world.overview != nil)
        world.feed.setPage(.cpu)
        #expect(world.overview == nil)
        await world.feed.settle()
        #expect(world.detail != nil)
        world.feed.setPage(.overview)
        #expect(world.detail == nil)
        await world.feed.settle()
        #expect(world.overview != nil)
        #expect(world.detail == nil)
    }

    /// Changing the range on the CPU detail and coming back: the overview at the old range is gone, never drawn under
    /// a toolbar that shows the new one.
    @Test func `coming back after a range change shows no model at the old range`() async {
        let world = await SystemFeedTests.shown()
        await world.show(.cpu)
        world.feed.setRange(.day)
        await world.feed.settle()
        world.feed.setPage(.overview)
        #expect(world.overview == nil)
        await world.feed.settle()
        #expect(world.overview?.range == .last24Hours)
    }

    /// Hidden and shown again on the same page, the model is kept to show at once; hidden on one page and shown on the
    /// other, the page left is let go as on a move.
    @Test func `hidden and shown again keeps the model, unless the page changed meanwhile`() async {
        let world = await SystemFeedTests.shown()
        let shown = world.overview
        world.feed.setPage(nil)
        #expect(world.overview == shown)
        world.feed.setPage(.overview)
        #expect(world.overview == shown)
        await world.feed.settle()
        world.feed.setPage(nil)
        world.feed.setPage(.cpu)
        #expect(world.overview == nil)
        await world.feed.settle()
        #expect(world.detail != nil)
    }

    // MARK: - The page come to draws its own lines

    /// The first round for the page come to reads the hour of its own lines and works its charts out, even with the
    /// page left's charts fresh: the CPU detail's user and system time are drawn at once, and the overview's memory on
    /// the way back.
    @Test func `the first model after a move draws its own lines at once`() async throws {
        let world = await SystemFeedTests.shown()
        await world.wakeup(at: 1)
        await world.show(.cpu)
        let detail = try #require(world.detail)
        for line in CPUDetailFeedTests.lines(of: detail) {
            #expect(line.history.points.count == 3601)
            let drawn = line.history.lines(in: detail.window, as: .fraction)
            #expect(drawn.first?.first?.time == detail.window.start)
        }
        #expect(detail.user.now.state(at: detail.now) == .value(0.17))
        #expect(detail.system.now.state(at: detail.now) == .value(0.06))
        await world.show(.overview)
        let overview = try #require(world.overview)
        #expect(overview.memory?.usage.history.points.count == 3601)
    }

    /// A wakeup taken in the same turn as the move asks for a round for the page left; that round is dropped, and the
    /// page come to is built once, from its own lines.
    @Test func `a round asked for the page left in the same turn as the move is dropped`() async throws {
        let world = await SystemFeedTests.shown()
        var updates: [VitalsUpdate] = []
        for sample in world.samples(at: 1) {
            await updates.append(world.provider.record(sample))
        }
        world.clock.set(World.start.addingTimeInterval(1))
        for update in updates {
            world.feed.take(update)
        }
        world.feed.setPage(.cpu)
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == 1)
        #expect(world.feed.detailsPublished == 1)
        let detail = try #require(world.detail)
        #expect(detail.user.history.points.count == 3601)
    }

    // MARK: - Nothing begun for the page left is shown

    @Test func `a stuck core list releases the feed and makes no lookups after close`() async throws {
        let held: SystemFeedDeadlineTests.Held
        let provider: ScriptedProvider
        let read: Task<Void, Never>
        do {
            let world = await World.make()
            provider = world.provider
            await world.record(from: -60)
            await provider.hold(.metrics)
            world.feed.setPage(.cpu)
            await provider.waitUntilHeld()
            read = try #require(world.feed.worker)
            for _ in 1 ... 12 {
                world.feed.setPage(.cpu)
                #expect(world.feed.worker == read)
                await world.show(.overview)
                #expect(world.overview != nil)
            }
            held = SystemFeedDeadlineTests.Held(world.feed)
            world.feed.close()
            await world.board.settle()
        }
        #expect(held.feed == nil)
        await provider.forgetPointReads()
        await provider.release()
        await read.value
        #expect(await provider.pointReads.isEmpty)
    }

    @Test func `a return visit starts once the cancelled lookup returns`() async throws {
        let world = await World.make()
        await world.provider.hold(.points)
        world.feed.setPage(.cpu)
        await world.provider.waitUntilHeld()
        let old = try #require(world.feed.worker)
        world.feed.setPage(nil)
        world.feed.setPage(.cpu)
        #expect(world.feed.worker == old)
        await world.provider.release()
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == 1)
        #expect(await world.provider.pointReads.filter { $0.metric == SystemLine.cpuUsage.metric }.count == 2)
    }

    /// Only the CPU detail reads the list of cores. Its read ignores cancellation, so the overview must be
    /// able to start and finish rounds while the old one is still held.
    @Test func `a hung core read leaves the overview free to work`() async throws {
        let world = await World.make()
        await world.record(from: -60)
        await world.provider.hold(.metrics)
        world.feed.setPage(.cpu)
        await world.provider.waitUntilHeld()
        let old = try #require(world.feed.worker)
        world.feed.setPage(.overview)
        guard old.isCancelled else {
            await world.provider.release()
            Issue.record("The CPU detail still holds the feed's work")
            return
        }
        await world.feed.settle()
        #expect(world.overview?.now == World.start)
        await world.wakeup(at: 1)
        #expect(world.overview?.now == World.start.addingTimeInterval(1))
        await world.provider.release()
        await old.value
        await world.wakeup(at: 2)
        #expect(world.feed.overviewsBuilt == 3)
        #expect(world.feed.detailsBuilt == 0)
    }

    /// A round for the CPU detail held while it builds the detail, when the person goes back to the overview: the
    /// detail it finishes is not built into the feed or published, and the overview is.
    @Test func `a CPU detail being built when the person goes back is not published`() async {
        let world = await CPUDetailFeedTests.shown()
        let built = world.feed.detailsBuilt
        await world.provider.hold(.metrics)
        var updates: [VitalsUpdate] = []
        for sample in world.samples(at: 1) {
            await updates.append(world.provider.record(sample))
        }
        world.clock.set(World.start.addingTimeInterval(1))
        for update in updates {
            world.feed.take(update)
        }
        await world.provider.waitUntilHeld()
        world.feed.setPage(.overview)
        await world.provider.release()
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built)
        #expect(world.detail == nil)
        #expect(world.overview?.now == World.start.addingTimeInterval(1))
    }

    /// The overview's begin still waiting for the source list when the person opens the CPU detail, and finishing
    /// after the CPU detail's: it changes nothing. The CPU detail is built once, a CPU read alone still makes its
    /// wakeup, and no round is asked for the overview.
    @Test func `a begin for the page left that finishes last changes nothing`() async {
        let gate = Signal()
        // Waited for in a task of its own: the move cancels the overview's begin, and a wait on the gate itself would
        // end there, before the CPU detail's begin or after it as it fell.
        let held = Task { await gate.wait() }
        let entered = Signal()
        let calls = Calls()
        let list = Set(SystemTable.laptop.keys)
        let world = await World.make(listing: {
            calls.count += 1
            if calls.count == 1 {
                entered.fire()
                await held.value
            }
            return list
        })
        await world.record(from: -3599)
        world.feed.setPage(.overview)
        await entered.wait()
        let old = world.feed.worker
        await world.show(.cpu)
        #expect(world.feed.detailsBuilt == 1)
        gate.fire()
        await old?.value
        #expect(await world.provider.pointReadsBeforeUpdates.count == 1)
        await world.feed.settle()
        #expect(await world.processes?.subscribers == 1)
        #expect(world.feed.detailsBuilt == 1)
        #expect(world.feed.overviewsBuilt == 0)
        let update = await world.provider.record(SystemSample.cpu(at: Self.base.addingTimeInterval(1), world.values))
        world.clock.set(World.start.addingTimeInterval(1))
        world.feed.take(update)
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == 2)
        #expect(world.detail?.now == World.start.addingTimeInterval(1))
    }

    /// The window tells the feed the page again at every change of the range, the occlusion or the app's visibility:
    /// the same page does not start again, so nothing is read or built for it.
    @Test func `the same page told again does not start again`() async {
        let world = await CPUDetailFeedTests.shown()
        let built = world.feed.detailsBuilt
        let worked = world.feed.chartsWorkedOut
        let detail = world.detail
        world.feed.setPage(.cpu)
        #expect(world.detail == detail)
        await world.feed.settle()
        #expect(world.feed.detailsBuilt == built)
        #expect(world.feed.chartsWorkedOut == worked)
    }

    // MARK: - While a page begins

    /// A range clicked in the first moment after the window opens, while the feed still waits for the source list: no
    /// model is built from an empty list (an overview with no panels, a CPU detail that cannot read), and the first
    /// one is at the range clicked, with everything the provider has.
    @Test(arguments: [SystemRoute.overview, .cpu])
    func `a range changed while the feed's first begin waits builds nothing from an empty list`(
        page: SystemRoute
    ) async throws {
        let gate = Signal()
        let entered = Signal()
        let list = Set(SystemTable.laptop.keys)
        let world = await World.make(listing: {
            entered.fire()
            await gate.wait()
            return list
        })
        await world.record(from: -3599)
        world.feed.setPage(page)
        await entered.wait()
        world.feed.setRange(.day)
        world.feed.refresh()
        for _ in 0 ..< 200 {
            await Task.yield()
        }
        #expect(world.overview == nil)
        #expect(world.detail == nil)
        gate.fire()
        await world.feed.settle()
        #expect(world.feed.overviewsBuilt + world.feed.detailsBuilt == 1)
        switch page {
        case .overview:
            let overview = try #require(world.overview)
            #expect(overview.range == .last24Hours)
            #expect(overview.cpu != nil && overview.memory != nil && overview.network != nil)
            #expect(overview.disk != nil && overview.battery != nil)
        case .cpu:
            let detail = try #require(world.detail)
            #expect(detail.range == .last24Hours)
            #expect(detail.usage.now.availability == .available)
            #expect(detail.cores.count == SystemValues.coreShares.count)
        }
    }
}

/// How many times something was called, on the main actor.
@MainActor
private final class Calls {
    var count = 0
}
