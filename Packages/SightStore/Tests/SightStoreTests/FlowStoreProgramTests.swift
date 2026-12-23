// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Clearing by program: a browser's program that connected for macOS or under another name, found by where it is and
/// who signed it (store.md §15.8).
struct FlowStoreProgramTests {
    /// A store in which each program connected for macOS once, to a place of its own.
    private static func each() async throws -> (fixture: FlowStoreFixture, flows: [MadeProgram: MadeFlow]) {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        var flows: [MadeProgram: MadeFlow] = [:]
        for (index, program) in MadeProgram.allCases.enumerated() {
            let number = UInt8(index + 1)
            flows[program] = try MadeFlow.seen(number, at: 5, to: number, program.forSystem(5000 + Int32(number)))
        }
        try await fixture.store.write(FlowBatch(changes: flows.values.map { try $0.opened(fixture.looks) }))
        return (fixture, flows)
    }

    private static func cleared(_ fixture: FlowStoreFixture) async throws -> Set<ConnectionID> {
        try await Set(fixture.records().filter(\.facts.isFarEndNotKept).map(\.facts.connection))
    }

    // MARK: - Which programs

    /// An unread copy goes with one that was read at the same path. An unread program anywhere else is left alone, and
    /// so is one at that very path whose signature says that it is something else.
    @Test func `a listed browser's programs are cleared whoever they connected for, and no other`() async throws {
        let (fixture, flows) = try await Self.each()
        let before = try await fixture.records()
        let result = try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(result == FlowScrubResult(connections: 4, compaction: .done))
        #expect(try await Self.cleared(fixture) == Set(flows.filter(\.key.isBrowsers).map(\.value.id)))
        for record in try await fixture.records() {
            let was = try #require(before.first { $0.facts.connection == record.facts.connection })
            #expect(record.facts == (record.facts.isFarEndNotKept ? was.facts.farEndNotKept() : was.facts))
            #expect(record.attribution == was.attribution)
        }
        let kept = MadeProgram.allCases.filter { !$0.isBrowsers }.compactMap { flows[$0]?.remote.value }
        #expect(try await fixture.number("SELECT count(*) FROM contact") == kept.count)
        #expect(try await fixture.number("SELECT count(*) FROM destination WHERE id > 1") == kept.count)
    }

    /// The copy was read on another day than this one connected.
    @Test func `a copy nobody read stays until one at its path was read, and then goes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let unread = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copyUnread.forSystem(5001))
        try await fixture.write(unread.opened(fixture.looks))
        #expect(try await fixture.runDay(at: 60) == 1)
        #expect(try await Self.cleared(fixture).isEmpty)

        let read = try MadeFlow.seen(2, at: 90000, to: 2, MadeProgram.copy.forSystem(5002))
        try await fixture.write(read.opened(fixture.looks))
        #expect(try await fixture.runDay(at: 90060) == 1)
        #expect(try await Self.cleared(fixture) == [unread.id, read.id])
    }

    /// The process connected twice, and only the second time was its signature there.
    @Test func `a signature learned later clears what the process did before`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let first = try MadeFlow.seen(1, at: 5, to: 1, MadeProgram.copyUnread.forSystem(5001))
        let second = try MadeFlow.seen(2, at: 9, to: 2, MadeProgram.copy.forSystem(5001))
        try await fixture.write(first.opened(fixture.looks), second.opened(fixture.looks, farEndNotKept: true))
        #expect(try await Self.cleared(fixture) == [second.id])
        try await fixture.runDay(at: 60)
        #expect(try await Self.cleared(fixture) == [first.id, second.id])
        #expect(await fixture.store.compaction == .owed)
    }

    /// What a program did inside an agent's session is the agent's.
    @Test func `a session keeps where a browser's program went for it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.ageContactHistory()
        let process = try MadeProgram.helper.process(5001)
        let inside = try MadeFlow.seen(1, at: 5, to: 1, Made.agent(process: process))
        let outside = try MadeFlow.seen(2, at: 6, to: 1, MadeProgram.helper.forSystem(5001))
        try await fixture.write(inside.opened(fixture.looks), outside.opened(fixture.looks))
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == 1)
        #expect(try await Self.cleared(fixture) == [outside.id])
        #expect(try await fixture.record(inside).firstContact.forMac == .known(true))
    }

    /// Nobody can tell what such a program is, and the pipeline keeps none of its far ends. Nothing would find them.
    @Test func `a program whose place is not known is not looked for`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let bare = try Made.attribution(of: .system, process: Made.bareProcess(5001))
        try await fixture.write(MadeFlow.seen(1, at: 5, to: 1, bare).opened(fixture.looks))
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == 0)
    }

    /// Two spellings of one name are equal as text and are two paths.
    @Test func `a path is compared by its bytes`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let (composed, apart) = ("/opt/caf\u{e9}/copy", "/opt/cafe\u{301}/copy")
        #expect(composed == apart)
        func process(_ pid: Int32, _ path: String, _ program: MadeProgram) throws -> FlowAttribution {
            let made = try program.process(pid)
            return try Made.attribution(of: .system, process: FlowProcess(
                key: made.key,
                path: .known(ObservedString(path)),
                name: made.name,
                signing: made.signing,
                parent: made.parent,
                account: made.account
            ))
        }
        let read = try MadeFlow.seen(1, at: 5, to: 1, process(5001, composed, .copy))
        let same = try MadeFlow.seen(2, at: 5, to: 2, process(5002, composed, .copyUnread))
        let other = try MadeFlow.seen(3, at: 5, to: 3, process(5003, apart, .copyUnread))
        try await fixture.write(
            read.opened(fixture.looks), same.opened(fixture.looks), other.opened(fixture.looks)
        )
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        #expect(try await Self.cleared(fixture) == [read.id, same.id])
    }

    // MARK: - When

    /// A day on which it finds nothing writes nothing for it, and a second scrub finds nothing.
    @Test func `a search that finds nothing writes nothing and owes nothing`() async throws {
        let (fixture, _) = try await Self.each()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let once = try await fixture.contents()
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
            == FlowScrubResult(connections: 0, compaction: .notOwed))
        #expect(try await fixture.store.clearPrograms() == nil)
        #expect(try await fixture.contents() == once)
    }

    @Test func `a program that joins the list is cleared when the list changes`() async throws {
        let (fixture, flows) = try await Self.each()
        let apps = BrowserList(bundlePaths: [ObservedString("/Applications/Browser.app")], signatures: [])
        #expect(try await fixture.store.scrubFarEnds(of: apps).connections == 0)
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == 4)
        #expect(try await Self.cleared(fixture) == Set(flows.filter(\.key.isBrowsers).map(\.value.id)))
    }

    /// The store does not remember the list, so the first scrub after a start does what the last day left.
    @Test func `the daily work passes over the browsers until it is told them`() async throws {
        let (fixture, _) = try await Self.each()
        let reopened = FlowStore(database: fixture.flows.database)
        try await reopened.runJobs(at: Made.time(60))
        #expect(await reopened.jobs.retention == nil, "the rest of the day was done")
        #expect(try await Self.cleared(fixture).isEmpty)
        #expect(try await reopened.scrubFarEnds(of: MadeProgram.browsers).connections == 4)
    }

    /// One transaction clears a program's connections and all they left, so a failure leaves nothing half done.
    @Test func `a clearing that fails leaves everything as it was, and is made whole the next time`() async throws {
        let (fixture, flows) = try await Self.each()
        let before = try await fixture.contents()
        try await fixture.flows.pool.write { connection in
            try connection.execute(sql: """
            CREATE TRIGGER made_up BEFORE DELETE ON destination BEGIN SELECT RAISE(ABORT, 'made up'); END
            """)
        }
        await #expect(throws: FlowSinkError.self) { try await fixture.store.scrubFarEnds(of: MadeProgram.browsers) }
        #expect(try await fixture.contents() == before)
        #expect(await fixture.store.compaction == .notOwed)
        try await fixture.flows.pool.write { try $0.execute(sql: "DROP TRIGGER made_up") }
        #expect(try await fixture.store.scrubFarEnds(of: MadeProgram.browsers).connections == 4)
        #expect(try await Self.cleared(fixture) == Set(flows.filter(\.key.isBrowsers).map(\.value.id)))
    }

    // MARK: - Later records

    /// Whoever writes was not told that the store cleared it by itself, and goes on giving its far end.
    @Test func `nothing brings back what the day's work cleared`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.scrubFarEnds(of: MadeProgram.browsers)
        let kinds: [(name: String, change: (inout MadeFlow) throws -> FlowChange)] = [
            ("seen again", { flow in
                flow.lastSeen = 80
                return try flow.updated()
            }),
            ("ended", { flow in
                flow.lastSeen = 80
                flow.end = try FlowEnd(time: Made.time(81), isExact: false, isInsideGap: false)
                return try flow.updated()
            }),
            ("ended inside a gap", { try $0.endedInsideGap(from: 5, to: 90) }),
            ("revised", { try $0.revised(MadeProgram.tool.forSystem(5000 + Int32($0.number), joinFlags: .revised)) }),
        ]
        var flows = try kinds.indices.map { index in
            let number = UInt8(index + 1)
            return try MadeFlow.seen(number, at: 5, to: number, MadeProgram.copyUnread.forSystem(
                5000 + Int32(number), joinFlags: .provisional
            ))
        }
        try await fixture.store.write(FlowBatch(changes: flows.map { try $0.opened(fixture.looks) }))
        let read = try MadeFlow.seen(9, at: 6, to: 9, MadeProgram.copy.forSystem(5009))
        try await fixture.write(read.opened(fixture.looks, farEndNotKept: true))
        try await fixture.runDay(at: 60)
        #expect(try await Self.cleared(fixture).count == 5)

        for (index, kind) in kinds.enumerated() {
            let revision = try await fixture.record(flows[index]).revision
            try await fixture.write(kind.change(&flows[index]))
            let record = try await fixture.record(flows[index])
            #expect(record.revision > revision, "\(kind.name) was written")
            #expect(record.facts.isFarEndNotKept, "\(kind.name)")
            #expect(record.facts.lastSeen == Made.time(flows[index].lastSeen), "\(kind.name)")
        }
        #expect(try await fixture.number("SELECT count(*) FROM contact") == 0)
        #expect(try await fixture.number("SELECT count(*) FROM destination") == 1)
    }
}
