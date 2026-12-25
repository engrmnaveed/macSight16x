// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
import SightExplain
@testable import SightFlows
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

    // MARK: - Before a start has a run

    /// A quit writes no end. So the last start's run is there with none until the next start opens its own, which can
    /// take a while, as on a full disk. And an erase takes every run away, and the numbers begin again.
    @Test func `the day says which runs were opened since Sight started`() async throws {
        let first = try await TimedStore.make(after: 40000)
        #expect(try await first.store.frame(ofDayFrom: Made.time(0)).runsOfThisStart.isEmpty)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 2)
        #expect(try await Self.runs(of: first) == [[1, 0, 1]])
        _ = await bench.quit()

        let second = try await first.relaunched(after: 1800)
        try await second.pull()
        #expect(try await Self.runs(of: second) == [[1, 0, 0]])
        bench = await second.bench(2)
        await bench.commit()
        #expect(try await Self.runs(of: second) == [[1, 1, 0], [2, 0, 1]])
        // Every part of the day has the same.
        let part = try await second.store.day(from: Made.time(0), after: nil, limit: 1)
        #expect(part.frame.runsOfThisStart.map(\.rawValue) == [2])

        _ = try await second.store.eraseActivity(at: #require(second.flows.database.storeTime?.time))
        bench.core.erase(at: bench.moment)
        #expect(try await Self.runs(of: second).isEmpty)
        await bench.subscribe()
        await bench.commit()
        #expect(try await Self.runs(of: second) == [[1, 0, 1]])
    }

    /// Sight quit before midnight and started after it. A page that asks before this start has a run is told that the
    /// looks of the evening go on. They were over before the day, and the page is not left with them.
    @Test func `the looks of the evening before go from the page once this start has a run`() async throws {
        let first = try await TimedStore.make(after: Self.day - 3600)
        var bench = await first.bench(1)
        try await first.pass(&bench, minutes: 20)
        _ = await bench.quit()

        let second = try await first.relaunched(after: 6000)
        try await second.pull()
        var page = Self.page(of: second, since: Self.day)
        try await page.read(at: Made.time(second.elapsed))
        #expect(page.inputs.compactMap(\.stretch).map(\.from) == [Made.time(Self.day - 3600)])
        #expect(page.inputs.compactMap(\.stretch).map(\.to) == [nil])

        let opened = second.elapsed
        bench = await second.bench(2)
        try await second.pass(&bench, minutes: 2)
        await bench.commit()
        for books in [2, 2] {
            try await page.read(at: Made.time(second.elapsed))
            #expect(page.books == books)
            #expect(Set(page.inputs.compactMap(\.stretch).map(\.from)) == [Made.time(opened)])
        }
    }

    /// The last start's clock was an hour behind and was put right. This start's was right from the beginning, so what
    /// its engine says needs nothing, although the only run there is moves by an hour.
    @Test func `a session told before this start has a run has the times of the Mac's clock`() async throws {
        let first = try await TimedStore.make(after: 40000, aheadBy: -3600)
        var bench = await first.bench(1)
        let path = "/opt/example/bin/told"
        try Self.feed(ToldLife(rootAt: path, now: bench.now).seam.snapshot(), to: &bench)
        try await first.pass(&bench, minutes: 3)
        first.setWall(aheadBy: 0)
        try await first.pass(&bench, minutes: 20)
        _ = await bench.quit()

        let second = try await first.relaunched(after: 1800)
        try await second.pull()
        // The benches' stream is behind the Mac's clock by this much. This start's engine reads one that is not.
        let behind = Made.time(0).timeIntervalSince(StoreBench.streamTime(0))
        let now = second.elapsed
        var seam = try ToldLife(rootAt: path, now: now + behind).seam
        let looked = StoreBench.streamTime(now + behind + 60)
        try seam.apply(.gap(#require(ObservationGap(
            from: StoreBench.streamTime(now + behind), to: looked, reason: .notRunning
        ))))
        seam.settle()
        var page = Self.page(of: second, since: 0)
        try await page.read(at: looked)
        let frame = try await second.store.frame(ofDayFrom: Made.time(0))
        #expect(frame.runs.map(\.progress.ended) == [nil] && frame.runsOfThisStart.isEmpty)
        let going = try #require(page.telling).sessionsGoingOn(in: seam.snapshot(), personUserID: 501)
        guard case let .known(sessions) = going.sessions else {
            Issue.record("the engine has looked")
            return
        }
        #expect(sessions.map(\.latestGapEnd) == [looked] && looked == Made.time(now + 60))
    }

    /// The feed's word on every session.
    private static func feed(_ snapshot: SessionSnapshot, to bench: inout StoreBench) throws {
        let latest = try #require(snapshot.latest)
        for session in snapshot.sessions {
            bench.core.take(.opened(session, at: latest), at: bench.moment)
        }
    }

    /// The day's runs: the number of each, and whether it is over and is of this start.
    private static func runs(of time: TimedStore) async throws -> [[Int64]] {
        let frame = try await time.store.frame(ofDayFrom: Made.time(0))
        return frame.runs.map { record in
            [
                record.id.rawValue, record.progress.ended == nil ? 0 : 1,
                frame.runsOfThisStart.contains(record.id) ? 1 : 0,
            ]
        }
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

    var stretch: LookedOnly? {
        guard case let .lookedOnly(stretch) = self else { return nil }
        return stretch
    }
}
