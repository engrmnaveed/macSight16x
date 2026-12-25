// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightFlows
@testable import SightStore
import Testing

/// What can be owed for something that was deleted (store.md §18), and how it comes to be.
enum OwedDebt: CaseIterable {
    /// A connection turned out to be a browser's.
    case revision
    /// The history was erased, and the files could not be rebuilt.
    case erase
    /// A browser came to be on the list, and what was stored of it could not be cleared.
    case list
    /// The daily search found a browser's program, and what is stored of it could not be cleared.
    case dailySearch
    /// An answer was taken back, and the log could not be emptied.
    case answer
}

/// A store in which any of them can be owed, on a made-up disk.
struct OwedWorld {
    static let browser = Made.appKey("/Applications/Browser.app")

    let disk = MadeRoom(free: nil)
    let rebuilds = Rebuilds()
    let fixture: FlowStoreFixture

    var store: FlowStore {
        fixture.store
    }

    var database: SightDatabase {
        fixture.flows.database
    }

    init() async throws {
        fixture = try await FlowStoreFixture.make(clock: HandClock(), rebuild: rebuilds.run, room: disk.room)
    }

    /// Has something owed, and leaves the disk with room and the rebuilds without a fault.
    func owe(_ debt: OwedDebt) async throws {
        defer {
            disk.free(nil)
            rebuilds.fail(nil)
        }
        switch debt {
        case .revision:
            try await Self.reviseToBrowser(1, in: fixture)
        case .erase:
            rebuilds.fail(.SQLITE_IOERR)
            #expect(try await store.eraseActivity(at: Made.time(500)) == .failed(.other))
        case .list:
            let app = try Made.app("/Applications/Browser.app", process: Made.process(4242))
            try await fixture.write(MadeFlow.exact(1, app).opened(fixture.exact))
            disk.free(0)
            await #expect(throws: FlowSinkError.writeFailed) { try await store.scrubFarEnds(of: [Self.browser]) }
        case .dailySearch:
            try await store.scrubFarEnds(of: MadeProgram.browsers)
            // The signature of the second says whose program the first was.
            let unread = try MadeFlow.seen(2, at: 5, to: 2, MadeProgram.copyUnread.forSystem(5001))
            let read = try MadeFlow.seen(3, at: 9, to: 3, MadeProgram.copy.forSystem(5002))
            try await fixture.write(unread.opened(fixture.looks))
            try await fixture.write(read.opened(fixture.looks, farEndNotKept: true))
            disk.free(0)
            await #expect(throws: FlowSinkError.writeFailed) { try await store.clearPrograms() }
        case .answer:
            try await takeBackAnAnswer()
        }
    }

    /// Opens a connection as a helper's and revises it to the browser.
    static func reviseToBrowser(_ number: UInt8, in fixture: FlowStoreFixture) async throws {
        let process = try Made.process(4242)
        let helper = try Made.app("/Applications/Helper.app", process: process, joinFlags: .provisional)
        let final = try Made.app("/Applications/Browser.app", process: process, joinFlags: .revised)
        let flow = try MadeFlow.exact(number, helper)
        try await fixture.write(flow.opened(fixture.exact))
        try await fixture.write(flow.revised(final, keepsFarEnd: false))
    }

    /// Takes an answer back while the log cannot be emptied, so that a copy of it stays.
    private func takeBackAnAnswer() async throws {
        let isEmptied: ProgramAnswerStore.EmptyLog = { _ in false }
        let answers = try #require(ProgramAnswerStore(
            database: database,
            build: "1",
            clock: ManualStoreClock(wall: Made.time(0)),
            emptyLog: isEmptied
        ))
        try await answers.keep(.agent, for: AnswerFixture.program(7))
        try await answers.takeBack(AnswerFixture.program(7))
        #expect(try await owesAnAnswer())
        #expect(try copiesOfTheAnswer() > 0)
    }

    // MARK: - What the file says

    /// Whether the clean-up after an answer is marked as owed.
    func owesAnAnswer() async throws -> Bool {
        try await database.pool.read(ProgramAnswerStore.owes)
    }

    /// How often the answer that was taken back stands in the files.
    func copiesOfTheAnswer() throws -> Int {
        try DatabaseFiles.copies(of: [Data("com.example.helper-7".utf8)], at: database.url)
    }

    func mark() async throws -> CompactionReason? {
        try await database.pool.read(SightDatabase.owedCompaction)
    }
}
