// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What can be owed for something that was deleted (store.md §18), and how it comes to be.
enum OwedDebt: CaseIterable {
    /// A connection turned out to be a browser's.
    case revision
    /// The history was erased, and the files could not be rebuilt.
    case erase
    /// The same, by another that has the file open.
    case anotherOpener
    /// A browser came to be on the list, and what was stored of it could not be cleared.
    case list
    /// The daily search found a browser's program, and what is stored of it could not be cleared.
    case dailySearch
    /// There is such a program, and no search was made since it is known for one.
    case notLookedFor
    /// An answer was taken back, and the log could not be emptied.
    case answer
}

/// A store in which any of them can be owed, on a made-up disk.
struct OwedWorld {
    static let browser = Made.appKey("/Applications/Browser.app")

    /// What the name of every host begins with that `connect(_:as:)` reaches.
    static let hosts = "planted-"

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

    /// Has something owed, for so many connections where it is for any, and leaves the disk with room and the rebuilds
    /// without a fault.
    func owe(_ debt: OwedDebt, connections: Int = 1) async throws {
        defer {
            disk.free(nil)
            rebuilds.fail(nil)
        }
        switch debt {
        case .revision:
            try await Self.reviseToBrowser(1, in: fixture)
        case .erase:
            try await connect(connections, as: Made.app(process: Made.process(4242)))
            rebuilds.fail(.SQLITE_IOERR)
            #expect(try await store.eraseActivity(at: Made.time(500)) == .failed(.other))
        case .anotherOpener:
            try await connect(connections, as: Made.app(process: Made.process(4242)))
            try await eraseElsewhere()
        case .list:
            try await connect(connections, as: Made.app("/Applications/Browser.app", process: Made.process(4242)))
            disk.free(0)
            await #expect(throws: FlowSinkError.writeFailed) { try await store.scrubFarEnds(of: [Self.browser]) }
        case .dailySearch:
            try await connectRenamedCopy(connections)
            disk.free(0)
            await #expect(throws: FlowSinkError.writeFailed) { try await store.clearPrograms() }
        case .notLookedFor:
            try await connectRenamedCopy(connections)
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

    /// A copy of a listed browser's program under another name connects while its signature is not read. That of the
    /// next one at the same path is, and says whose program the first was.
    func connectRenamedCopy(_ connections: Int) async throws {
        try await store.scrubFarEnds(of: MadeProgram.browsers)
        try await connect(connections, as: MadeProgram.copyUnread.forSystem(5001))
        try await fixture.write(knownCopy())
    }

    /// The connection by which the copy is known.
    func knownCopy() throws -> FlowChange {
        try MadeFlow.seen(3, at: 9, to: 3, MadeProgram.copy.forSystem(5002))
            .opened(fixture.looks, farEndNotKept: true)
    }

    /// Opens so many connections of an app that is no browser, each to a host of its own.
    func connect(_ connections: Int) async throws {
        try await connect(connections, as: Made.app(process: Made.process(4343)))
    }

    /// Opens so many connections of one actor, each to a host of its own. The names come in no order, so rows are moved
    /// as pages fill up, and copies of them stay.
    private func connect(_ connections: Int, as attribution: FlowAttribution) async throws {
        let changes = try (1 ... connections).map { number in
            var flow = try MadeFlow.exact(1, attribution)
            flow.identifier = ConnectionID(rawValue: UUID())
            let name = Self.hosts + String(UInt64(number) &* 0x9E37_79B9_7F4A_7C15, radix: 36) + ".example.net"
            flow.hostName = .known(ObservedHostName(name: ObservedString(name), source: .flow))
            return try flow.opened(fixture.exact)
        }
        for part in changes.parts(of: 200) {
            try await store.write(FlowBatch(changes: Array(part)))
        }
    }

    /// Erases the history by a second opening of the file, which cannot rebuild it.
    private func eraseElsewhere() async throws {
        let other = try await SightDatabase.open(at: database.url)
        let failing = Rebuilds()
        failing.fail(.SQLITE_IOERR)
        let second = FlowStore(database: other, clock: HandClock(), rebuild: failing.run)
        #expect(try await second.eraseActivity(at: Made.time(500)) == .failed(.other))
        #expect(other.close())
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

    /// How often a name of one of the hosts stands in the files.
    func copiesOfTheHosts() throws -> Int {
        try DatabaseFiles.copies(of: [Data(Self.hosts.utf8)], at: database.url)
    }

    func mark() async throws -> CompactionReason? {
        try await database.pool.read(SightDatabase.owedCompaction)
    }
}
