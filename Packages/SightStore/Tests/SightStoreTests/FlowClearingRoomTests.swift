// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Clearing on a disk that has too little room for it (store.md §15.8).
@Suite(.timeLimit(.minutes(25)))
struct FlowClearingRoomTests {
    private static let browser = Made.appKey("/Applications/Browser.app")

    /// The rows of ten connections of the first hour that are not cleared, whether each second one is or few are.
    private static let gone = stride(from: 2, through: 20, by: 2).map(String.init).joined(separator: ", ")

    /// A store on a made-up disk, with one connection of an app that is not listed yet and one of a program that is
    /// not known yet to be a browser's.
    private static func stored(_ disk: MadeRoom) async throws -> FlowStoreFixture {
        let fixture = try await FlowStoreFixture.make(room: disk.room)
        let app = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        try await fixture.open([
            MadeFlow.seen(1, at: 5, to: 1, app),
            MadeFlow.seen(2, at: 5, to: 2, MadeProgram.copyUnread.forSystem(5001)),
        ])
        return fixture
    }

    // MARK: - How much is asked for

    @Test func `room is asked for by the rows, and never for more than the whole file`() {
        let page: Int64 = 4096 + 24
        let spare = DiskRoom.spare
        func needed(_ connections: Int64, _ contacts: Int64, _ minutes: Int64, _ hours: Int64) -> Int64 {
            let extent = FlowClearingExtent(
                connections: connections, contacts: contacts, minutes: minutes, hours: hours
            )
            return DiskRoom.neededToClear(extent, pages: 1000, pageSize: 4096) - spare
        }
        #expect(needed(1, 0, 0, 0) == 5 * page && needed(0, 1, 0, 0) == 10 * page)
        #expect(needed(0, 0, 1, 0) == 8 * page && needed(0, 0, 0, 1) == 4 * page)
        #expect(needed(10, 10, 10, 10) == 270 * page)
        #expect(needed(200, 1, 0, 0) == 1000 * page)
        #expect(needed(.max, 0, 0, 0) == 1000 * page && needed(1, .max / 10, .max / 8, 1) == 1000 * page)
    }

    /// Who made the connections that are cleared.
    enum Cleared: CaseIterable {
        /// An app, which joins the list.
        case app
        /// One of macOS's programs. Ten connections of another of them are gone, so that what they left is made again
        /// too: ten contacts, and the rows of ten minutes.
        case program
        /// One of an agent's sessions. Ten connections of another of them are gone, and only their ten contacts are
        /// made again: a minute's rows are each of one session.
        case session

        func maker(isCleared: Bool) throws -> FlowAttribution {
            switch self {
            case .app where isCleared: try Made.app("/Applications/Browser.app", process: Made.process(4242))
            case .app: try Made.app(process: Made.process(4243))
            case .program: try (isCleared ? MadeProgram.copy : .tool).forSystem(isCleared ? 4242 : 4243)
            case .session: try (isCleared ? MadeRoot.added : .addedHonest).tool(isCleared ? 4242 : 4243)
            }
        }

        /// The pages of what those ten left.
        var pagesOfGone: Int64 {
            switch self {
            case .app: 0
            case .program: 10 * 10 + 10 * 8
            case .session: 10 * 10
            }
        }
    }

    /// Where few of many connections are cleared, each lies apart from every other: another hour, another place,
    /// another page of each index. That is the most one can change. Where half of them are, the file is the bound.
    @Test(arguments: [500, 2], Cleared.allCases)
    func `the log a clearing leaves is no larger than the room that was asked for`(
        each: Int,
        cleared: Cleared
    ) async throws {
        let (disk, log) = (MadeRoom(free: nil), LogBeforeRebuild())
        let fixture = try await FlowStoreFixture.make(rebuild: log.run, room: disk.room)
        let count = 24000
        let (own, other) = try (cleared.maker(isCleared: true), cleared.maker(isCleared: false))
        for start in stride(from: 0, to: count, by: 4000) {
            try await fixture.open((start ..< start + 4000).map { number in
                var flow = try MadeFlow.seen(1, at: Double(number) * 60, number % each == 0 ? own : other)
                flow.identifier = Made.id(number)
                // The places in no order, so that those of the app lie apart as well. Nearly each is reached twice.
                let place = UInt64(number * 7919 % (count / 2 - 1))
                flow.remote = .known(Endpoint(
                    address: .ipv6(high: 0x2001_0DB8_0000_0000, low: place),
                    port: 443
                ))
                return flow
            })
        }
        try await fixture.rollOnly()
        if cleared != .app {
            try await fixture.flows.pool.write { try $0.execute(sql: "DELETE FROM flow WHERE id IN (\(Self.gone))") }
        }
        await fixture.flows.database.emptyLog()
        let pages = try await fixture.number("PRAGMA page_count")
        disk.free(0)
        _ = try? await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        guard case let .failed(.noRoom(needed?)) = fixture.store.clearing else {
            Issue.record("it says \(String(describing: fixture.store.clearing))")
            return
        }
        let asked = (needed - DiskRoom.spare) / (4096 + 24)
        #expect(asked == (each == 2 ? Int64(pages) : 27 * 48 + cleared.pagesOfGone))
        disk.free(nil)
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == count / each)
        let size = try #require(log.size)
        #expect(size > 1 << 20 && size <= needed, "\(size) of \(needed)")
        #expect(each == 2 || size <= needed - DiskRoom.spare, "\(size) of \(needed), with nothing to spare")
    }

    /// One app goes whole and of another, into which somebody put a program, only the browser's connections do. Both go
    /// in one transaction, whose pages the log holds until it is over.
    @Test func `an app that goes whole and one that goes in part are asked for together`() async throws {
        let disk = MadeRoom(free: nil)
        let fixture = try await FlowStoreFixture.make(room: disk.room)
        let (whole, own) = try (
            Made.app("/Applications/Whole.app", process: PlaceProgram.own.process(5001)),
            PlaceProgram.own.attribution(as: .app, 5002)
        )
        let (planted, other) = try (PlaceProgram.planted.attribution(as: .app, 5003), Made.app(named: "Other", 6000))
        // Ten of each among the first thousand. The rest are for a file that is larger than what is asked for.
        try await fixture.open((0 ..< 8000).map { number in
            let who = number < 1000 ? [whole, own, planted, other][min(number % 100, 3)] : other
            var flow = try MadeFlow.seen(1, at: Double(number) * 60, who)
            flow.identifier = Made.id(number)
            flow.remote = .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: UInt64(number)), port: 443))
            return flow
        })
        try await fixture.rollOnly()
        func list(_ apps: String...) -> BrowserList {
            BrowserList(bundlePaths: apps.map { ObservedString($0) }, signer: .team("BROWSERTEAM"), signatures: [])
        }
        func asked(_ browsers: BrowserList) async throws -> Int64 {
            disk.free(0)
            _ = try? await fixture.store.scrubFarEnds(of: browsers)
            guard case let .failed(.noRoom(needed?)) = fixture.store.clearing else { return 0 }
            return needed
        }
        let app = "/Applications/Whole.app"
        // Each has ten connections to clear, with a contact, a row of a minute and one of an hour for each: 27 pages.
        let page: Int64 = 4096 + 24
        #expect(try await asked(list(app)) == 270 * page + DiskRoom.spare)
        #expect(try await asked(list(PlaceProgram.app)) == 270 * page + DiskRoom.spare)
        let both = try await asked(list(app, PlaceProgram.app))
        #expect(both == 540 * page + DiskRoom.spare)
        disk.free(both - 1)
        await #expect(throws: FlowSinkError.writeFailed) {
            try await fixture.store.scrubFarEnds(of: list(app, PlaceProgram.app))
        }
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination = 1") == 0)
        disk.free(both)
        #expect(try await fixture.store.scrubFarEnds(of: list(app, PlaceProgram.app)).connections == 20)
    }

    // MARK: - Too little

    @Test func `a clearing there is no room for is not begun, and says how much it needs`() async throws {
        let disk = MadeRoom(free: 0)
        let fixture = try await Self.stored(disk)
        let before = try await fixture.contents()
        await fixture.flows.database.emptyLog()
        await #expect(throws: FlowSinkError.writeFailed) {
            try await fixture.store.scrubFarEnds(of: [Self.browser])
        }
        guard case let .failed(.noRoom(needed?)) = fixture.store.clearing else {
            Issue.record("it says \(String(describing: fixture.store.clearing))")
            return
        }
        #expect(try await fixture.contents() == before)
        #expect(await fixture.store.compaction == .notOwed)
        await #expect(throws: FlowReadError.clearing(.failed(.noRoom(needed: needed)))) {
            try await fixture.store.openConnections()
        }
        disk.free(needed - 1)
        await #expect(throws: FlowSinkError.writeFailed) {
            try await fixture.store.scrubFarEnds(of: [Self.browser])
        }
        disk.free(needed)
        #expect(try await fixture.store.scrubFarEnds(of: [Self.browser]).connections == 1)
        #expect(fixture.store.clearing == nil)
        #expect(await fixture.store.compaction == .failed(.noRoom), "which needs more")
    }

    /// Every start names the list, on a full disk too, and then nothing has to be cleared.
    @Test func `one that finds nothing to clear asks for no room`() async throws {
        let disk = MadeRoom(free: 0)
        let fixture = try await Self.stored(disk)
        try await fixture.store.scrubFarEnds(of: [Made.appKey("/Applications/Another.app")])
        #expect(disk.asked == 0 && fixture.store.clearing == nil)
    }

    @Test func `where nothing says how much room there is it is tried`() async throws {
        let disk = MadeRoom(free: nil)
        let fixture = try await Self.stored(disk)
        #expect(try await fixture.store.scrubFarEnds(of: [Self.browser]).connections == 1)
        #expect(disk.asked == 2, "for the clearing, and for the compaction after it")
    }

    /// The day goes on without it.
    @Test func `the daily one is not begun either, and is tried again after a while`() async throws {
        let disk = MadeRoom(free: nil)
        let fixture = try await Self.stored(disk)
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        try await fixture.write(
            MadeFlow.seen(3, at: 9, to: 3, MadeProgram.copy.forSystem(5002)).opened(fixture.looks, farEndNotKept: true)
        )
        disk.free(0)
        let asked = disk.asked
        await #expect(throws: FlowSinkError.writeFailed) { try await fixture.store.runJobs(at: Made.time(60)) }
        #expect(disk.asked == asked + 1)
        #expect(await fixture.store.jobs.lastRetained == FlowRetentionDay.day(of: Made.time(60).stored))
        for minute in 2 ... 10 {
            try await fixture.store.runJobs(at: Made.time(Double(minute) * 60))
        }
        #expect(disk.asked == asked + 1, "not before ten minutes have passed")
        disk.free(nil)
        try await fixture.store.runJobs(at: Made.time(11 * 60))
        #expect(fixture.store.clearing == nil)
        #expect(try await fixture.number("SELECT count(*) FROM flow WHERE destination = 1") == 3)
    }

    /// The disk was full before the clearing was done, whatever it said of its room at the start.
    @Test func `a disk that fills up meanwhile is said as one with no room`() {
        #expect(FlowClearingFailure(DatabaseError(resultCode: .SQLITE_FULL)) == .noRoom(needed: nil))
        #expect(FlowClearingFailure(DatabaseError(resultCode: .SQLITE_IOERR)) == .databaseFailed)
        #expect(FlowClearingFailure(NoRoom(needed: 5)) == .noRoom(needed: 5))
    }
}
