// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

/// Replays interleavings one event at a time. The store ignores cancellation, and even a late reply is
/// released by hand. The store either covers the whole range or fails. Neither establishes a late start.
@Suite(.hangCeiling)
@MainActor
struct SystemFeedSequenceTests {
    typealias Pass = SystemFeedMergeTests
    typealias World = SystemWorld

    @Test(arguments: Array(1 ... 200) + Array(8201 ... 8400))
    func `changes of page and time while reading history`(seed: Int) async throws {
        let sources = [CPUFacts.source, BatteryMetric.source, NetworkMetrics.source]
        let table = SystemTable.laptop.filter { sources.contains($0.key) }
        let world = await World.make(table: table, history: .opening, range: .day, keepsTimeOrder: true)
        let battery = try #require(table[BatteryMetric.source])
        let run = Run(world: world, seed: UInt64(seed), battery: battery)
        if !seed.isMultiple(of: 10) {
            await run.store.fail(with: .readFailed)
        }
        await run.store.hold()
        world.feed.setPage(.overview)
        await world.feed.settle(awaitingHistory: false)
        for step in 1 ... 150 {
            await run.step(step)
        }
        world.feed.close()
        await run.step(151, release: true)
        #expect(world.overview == nil && world.detail == nil)
    }

    @MainActor
    final class Run {
        let world: World
        let store = FixtureHistory.known(0.4, through: .distantFuture)
        let battery: SourceCapabilities
        var seed: UInt64
        var seconds: TimeInterval = 0
        var passes: [Double] = []
        var lastPass: TimeInterval = 0
        var reads: [Task<Void, Never>] = []
        var deadline = Signal()

        init(world: World, seed: UInt64, battery: SourceCapabilities) {
            self.world = world
            self.seed = seed
            self.battery = battery
            world.feed.charts.reader.wait = { [deadline] _ in await deadline.wait() }
        }

        func pick(_ count: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1
            return Int(seed >> 32) % count
        }

        func step(_ step: Int, release: Bool = false) async {
            let feed = world.feed
            let reader = feed.charts.reader
            let before = feed.storeReads
            let points = await world.provider.pointReads.count
            let page = feed.page
            let event = release ? 0 : pick(19)
            let next = Signal()
            reader.wait = { _ in await next.wait() }
            let previous = reader.tasks.last
            let expires = event == 2 && previous != nil && !reader.isOverdue
            await perform(event)
            await feed.settle(awaitingHistory: false)
            if reader.tasks.last != previous {
                deadline = next
            }
            let started = feed.storeReads - before
            let route = String(describing: feed.page)
            let whereInRun = Comment(rawValue: "Step \(step), event \(event), \(seconds) s, \(route)")
            if expires {
                checkDeadline(whereInRun)
            }
            #expect(started <= 1, whereInRun)
            if event <= 2 || feed.page == nil {
                #expect(started == 0, whereInRun)
            }
            if feed.page == nil {
                #expect(await world.provider.pointReads.count == points, whereInRun)
            }
            if started == 1, let read = reader.tasks.first {
                reads.append(read)
            }
            // A previous range can still occupy the store, but its task must already be cancelled.
            #expect(reads.filter { !$0.isCancelled }.count <= 1, whereInRun)
            if feed.page == nil || page != feed.page {
                passes = []
            }
            if passes.count >= 2, seconds - lastPass <= SystemProcessLists.maximumAge {
                #expect(Pass.coresShown(world).map { passes.suffix(2).contains($0) } == true, whereInRun)
            }
            checkCaptions(whereInRun)
        }

        func perform(_ event: Int) async {
            let feed = world.feed
            switch event {
            case 0 ... 2:
                await finishWait(timeout: event == 2)
            case 3:
                world.history.open(store)
                feed.refresh()
            case 4:
                feed.setPage([.overview, .cpu, nil][pick(3)])
            case 5, 6:
                feed.setRange(SystemRange.allCases[pick(4)])
            case 7:
                let capabilities = pick(2) == 0 ? battery : .unavailable(.hardwareAbsent)
                await feed.take(world.provider.set(capabilities, of: BatteryMetric.source))
            case 8:
                // A sleep or a clock change moves wall time alone. The waking deadline does not advance.
                advance([1801, -90, 59][pick(3)])
                passes = []
            case 9:
                feed.refresh()
            case 10 ... 13:
                await pass(changingRange: event == 10)
            case 18:
                feed.hourErased()
            default:
                advance(1)
                await world.wakeup(at: seconds, awaitingHistory: false)
            }
        }

        func finishWait(timeout: Bool) async {
            if timeout {
                if pick(2) == 0 {
                    advance(pick(2) == 0 ? -90 : 1801)
                    passes = []
                }
                deadline.fire()
                await world.feed.charts.reader.tasks.last?.value
                return
            }
            await store.release()
            for read in reads {
                await read.value
            }
            reads = []
            await store.hold()
        }

        func pass(changingRange: Bool) async {
            let feed = world.feed
            guard feed.page != nil else { return }
            // A clock turned back just before the next pass can repeat the previous pass's time.
            if !passes.isEmpty, pick(3) == 0 {
                advance(lastPass - seconds - 2)
            }
            advance(2)
            lastPass = seconds
            let cores = (passes.last ?? 0).truncatingRemainder(dividingBy: 11) + 1
            passes.append(cores)
            if changingRange {
                await world.provider.hold(.points)
            }
            feed.take(Pass.pass(at: seconds, cores: cores))
            if changingRange, feed.worker != nil {
                await world.provider.waitUntilHeld()
                feed.setRange(SystemRange.allCases[pick(4)])
            }
            if changingRange {
                await world.provider.release()
            }
        }

        func advance(_ interval: TimeInterval) {
            seconds += interval
            world.clock.set(World.start.addingTimeInterval(seconds))
        }

        func checkDeadline(_ step: Comment) {
            let cpu = world.detail?.usage ?? world.overview?.cpu?.usage
            let range = world.detail?.range ?? world.overview?.range
            let now = world.detail?.now ?? world.overview?.now
            #expect(now == world.clock.now && cpu != nil, step)
            // A clock jump may bring the whole hour into memory while the store is answering.
            let since = world.clock.now.addingTimeInterval(-3600)
            let first = world.feed.tails.points[.cpuUsage]?.first?.time
            let tolerance = SourceReader.slowest(SystemTable.cpu) + VitalSeries.holdSlack
            let covered = range == .lastHour && (first ?? .distantFuture) <= since.addingTimeInterval(tolerance)
            #expect((cpu?.note.missingHistory == nil) == covered, step)
        }

        func checkCaptions(_ step: Comment) {
            for line in SystemFeedDeadlineTests.lines(world) {
                let first = line.history.points.first?.time
                let note = line.note
                switch note.missingHistory?.shown {
                case .nothing:
                    #expect(first == nil, step)
                case let .since(start):
                    #expect(first.map { $0 >= start } == true, step)
                    #expect(note.recordedSince == start, step)
                case .lastHour:
                    #expect(first != nil, step)
                case nil:
                    #expect(note.recordedSince == nil, step)
                }
            }
            let formatter = FixedRendering.formatter
            if let detail = world.detail {
                let caption = CPUDetailModel(detail, formatter: formatter).history.caption
                verify(caption, [detail.usage, detail.user, detail.system], at: detail.now, step)
            }
            if let overview = world.overview, let network = overview.network {
                let panels = SystemPanelModel.all(in: overview, formatter: formatter)
                let caption = panels.first { $0.id == .network }?.caption
                verify(caption, [network.received, network.sent], at: overview.now, step)
                if let shared = SystemPanelModel.captions(of: panels).shared {
                    #expect(panels.allSatisfy { $0.caption == shared }, step)
                }
            }
        }

        func verify(_ caption: String?, _ lines: [SystemMetricLine], at time: Date, _ step: Comment) {
            guard let caption, caption.contains("this chart") else { return }
            for line in lines {
                #expect(line.note.caption(now: time, formatter: FixedRendering.formatter) == caption, step)
            }
        }
    }
}
