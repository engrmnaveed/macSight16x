// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// The day a page is told where store time never followed the Mac's clock (store.md §7 and §15.12), through the
/// pipeline's core and a real file.
@Suite(.timeLimit(.minutes(25)))
struct StoredDayClockTests {
    private static let day = 86400.0

    /// The second start of Sight has its clock an hour off, and its pipeline opens after a quarter of an hour: the
    /// disk had no room to clear. The clock is right from then on, and store time stays an hour off for as long as
    /// Sight runs. It is ten to eleven at night with a store that is past midnight soon, or ten past midnight with one
    /// that has the day before.
    @Test(arguments: [(day - 4200, 3600.0), (day + 600, -3600.0)])
    func `today is the person's day, at the times of the Mac's clock`(started: Double, error: Double) async throws {
        let first = try await TimedStore.make(after: started - 7200)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        await bench.commit()
        first.setWall(aheadBy: error)
        let second = try await first.relaunched(after: 6000)
        try await second.pass(minutes: 16)
        second.setWall(aheadBy: 0)
        try await second.pass(minutes: 1)
        let opened = second.elapsed
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 20)
        await bench.commit()
        #expect(second.storeTime == second.elapsed + error)

        let midnight = (second.elapsed / Self.day).rounded(.down) * Self.day
        var page = Self.page(of: second, since: midnight)
        try await page.read(at: Made.time(second.elapsed))
        let told = page.inputs.compactMap(\.connection).filter { $0.firstSeen >= Made.time(started) }
        #expect(told.map(\.firstSeen) == [Made.time(opened), Made.time(opened)])
        #expect(told.last?.lastSeen == Made.time(second.elapsed))
        // It was not running until it started, and then not looking until the pipeline opened.
        let gaps = page.inputs.compactMap(\.gap).filter { $0.stream == .connections }
        #expect(gaps.suffix(2).map(\.reason) == [.notRunning, .notLooking].map { .known($0) })
        #expect(gaps.suffix(2).map(\.to) == [started, opened].map(Made.time))
        // What was stored before the clock was wrong is told by the same difference.
        #expect(gaps.suffix(2).map(\.from) == [started - 6000 - error, started].map(Made.time))
        // Before that is the time until Sight ran for the first time, if it was today.
        let firstRun = started - 7200 - error
        #expect(gaps.dropLast(2).map(\.to) == (firstRun > midnight ? [Made.time(firstRun)] : []))

        // The next minute goes on with the same book.
        try await second.pass(&bench, minutes: 1)
        await bench.commit()
        try await page.read(at: Made.time(second.elapsed))
        #expect(page.books == 1)
    }

    /// A correction that the store follows moves what is stored and takes the difference back, both at once. The page
    /// is told the day once more, with the times it had.
    @Test(arguments: [3600.0, -3600])
    func `a correction that is followed leaves the page the same times`(error: Double) async throws {
        let first = try await TimedStore.make(after: Self.day / 2)
        try await first.pass(minutes: 1)
        first.setWall(aheadBy: error)
        let second = try await first.relaunched(after: 7200)
        let opened = second.elapsed
        var bench = await second.bench(1)
        try await second.pass(&bench, minutes: 3)
        await bench.commit()
        var page = Self.page(of: second, since: 0)
        // The Mac's clock itself is wrong here, and the page goes by it.
        try await page.read(at: Made.time(second.elapsed + error))
        #expect(page.inputs.compactMap(\.connection).last?.firstSeen == Made.time(opened + error))

        second.setWall(aheadBy: 0)
        try await second.pass(&bench, minutes: 2)
        await bench.commit()
        try await page.read(at: Made.time(second.elapsed))
        #expect(page.books == 2)
        #expect(page.inputs.compactMap(\.connection).last?.firstSeen == Made.time(opened))
        #expect(page.inputs.compactMap(\.connection).last?.lastSeen == Made.time(second.elapsed))
    }

    private static func page(of time: TimedStore, since midnight: Double) -> ToldPage {
        let names = DayNames(agents: [], browsers: PipelineProgram.browsers)
        return ToldPage(StoredDays(store: time.store, sources: [.sampling], names: names) { _ in Made.time(midnight) })
    }
}

private extension BurstGrouper.Input {
    var connection: ConnectionActivity? {
        guard case let .connection(record) = self else { return nil }
        return record
    }

    var gap: StreamGap? {
        guard case let .gap(gap) = self else { return nil }
        return gap
    }
}
