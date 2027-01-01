// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
@testable import SightUI
import SightVitals
import Testing

@Suite(.hangCeiling)
@MainActor
struct SystemChartContinuityTests {
    /// Watching stopped at 09:59:31.010, just before the delayed step. The previous read at
    /// 09:59:26.050 and next at 10:00:31.050 are consecutive, 65 seconds apart.
    @Test func `a change of battery pace at the left edge survives a fresh visit`() async throws {
        let store = FixtureHistory.known(0.4, through: History.base)
        var world = await SystemWorld.make(history: .open(store))
        world.stopped = [BatteryMetric.source: -5000]
        await world.record(from: -33, through: 3566)
        let previous = History.at(-33.95)
        let now = History.at(3566.5)
        let times = [History.at(-38.95), previous] + (0 ... 58).map { History.at(Double(31 + $0 * 60) + 0.05) }
        await world.provider.record(times.map { SystemSample.battery(at: $0, SystemValues()) })
        world.clock.set(now)
        var feed = world.feed
        for visit in 0 ... 4 {
            switch visit {
            case 1: feed.setPage(nil)
            case 2: await world.show(.cpu)
            case 3:
                feed.close()
                feed = SystemFeed(
                    provider: ReadingsOnly(source: world.provider), now: world.clock.closure,
                    sources: { Set(SystemTable.laptop.keys) }, history: world.history,
                    processes: world.processes, board: world.board
                )
            case 4:
                feed.setRange(.day)
                await feed.settle()
                #expect(feed.overview?.battery?.charge.note.hasBreaks == false)
                feed.setRange(.hour)
            default: break
            }
            feed.setPage(.overview)
            await feed.settle()
            let line = try #require(feed.overview?.battery?.charge)
            let window = ChartRange.lastHour.window(endingAt: now)
            let runs = SystemChartGeometry.readings(of: line.drawn, in: window, columns: 550)
            #expect(runs.count == 1 && runs.first?.first?.time == window.start, "visit \(visit)")
            #expect(!line.note.hasBreaks && line.note.recordedSince == nil, "visit \(visit)")
            #expect(line.history.points.first?.time == previous)
            #expect(await store.reads.count == (visit == 4 ? 1 : 0))
        }
        // A gap just outside the window still separates those reads. Never interpolate across it.
        await world.provider.record(History.gap(-33.8, -33.6), of: BatteryMetric.source)
        feed.refresh()
        await feed.settle()
        let broken = try #require(feed.overview?.battery?.charge)
        let window = ChartRange.lastHour.window(endingAt: now)
        #expect(broken.drawn.lines(in: window).first?.first?.time == History.at(31.05))
        #expect(broken.note.breaks == [DateInterval(start: window.start, end: History.at(31.05))])
        feed.close()
    }

    @Test(arguments: [0.5, 0.9])
    func `a peak needs the two CPU shares to add up to the total`(usage: Double) async throws {
        var values = SystemValues()
        values.user = { _ in 0.4 }
        values.system = { _ in 0.4 }
        values.usage = { _ in usage }
        let world = await CPUDetailFeedTests.shown(values: values, from: -5)
        let detail = try #require(world.detail)
        #expect(CPUDetailModel(detail, formatter: FixedRendering.formatter).history.peak == nil)
        world.feed.close()
    }

    @Test(arguments: SystemRange.allCases)
    func `the peak and spoken highs agree with the newest reading over a bucket mean`(range: SystemRange) async throws {
        let world = await SystemWorld.make(range: range)
        var values = SystemValues()
        values.user = { (5 ... 6).contains(History.seconds($0)) ? 0.5 : 0.1 }
        values.system = { (5 ... 6).contains(History.seconds($0)) ? 0.3 : 0.1 }
        values.usage = { (5 ... 6).contains(History.seconds($0)) ? 0.8 : 0.2 }
        await world.provider.record((-60 ... 7).map { SystemSample.cpu(at: History.at(Double($0)), values) })
        world.clock.set(History.at(7.2))
        await world.show(.cpu)
        let detail = try #require(world.detail)
        let history = CPUDetailModel(detail, formatter: FixedRendering.formatter).history
        let hour = range == .hour
        #expect(history.peak?.hasPrefix(hour ? "Peak 80%" : "Peak 20%") == true)
        for line in [detail.user, detail.system] {
            let runs = SystemChartGeometry.readings(of: line.drawn, in: detail.window, columns: 1)
            let high = try #require(runs.joined().map(\.value).max())
            let spoken = FixedRendering.formatter.spokenPercent(fraction: high)
            #expect(history.spoken.value.contains("highest \(spoken) at"))
        }
        world.feed.close()
    }
}
