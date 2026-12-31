// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// A day is read in parts, each of one moment, and comes out as it is stored (store.md §15.7).
struct FlowStoreDayTests {
    /// The day of these tests begins at 100.
    private static let start = Made.time(100)

    private static func numbers(_ records: [FlowRecord]) -> [UInt8] {
        records.map(\.facts.connection.rawValue.uuid.15)
    }

    /// A connection seen from one second to another, and ended then unless it goes on.
    private static func flow(_ number: UInt8, _ first: Double, to end: Double?) throws -> MadeFlow {
        var flow = try MadeFlow.seen(number, at: first)
        flow.end = try end.map { try FlowEnd(time: Made.time($0), isExact: false, isInsideGap: false) }
        return flow
    }

    // MARK: - Which connections

    @Test func `a day has what was first seen in it and what was open or ended in it`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let flows = try [
            Self.flow(1, 100, to: 100), Self.flow(2, 150, to: nil), Self.flow(3, 120, to: 130),
            Self.flow(4, 50, to: nil), Self.flow(5, 40, to: 130), Self.flow(6, 99.75, to: 100),
            Self.flow(7, 10, to: 99.75), Self.flow(8, 99, to: 99), Self.flow(9, 120, to: nil),
        ]
        for flow in flows {
            try await fixture.write(flow.opened(fixture.looks))
        }
        let part = try await fixture.store.day(from: Self.start, after: nil, limit: 100)
        // Those seen at one moment come in the order they were stored.
        #expect(Self.numbers(part.page.records) == [5, 4, 6, 1, 3, 9, 2])
        #expect(part.page.unreadable == 0 && !part.page.isCut && !part.hasMore)
        #expect(part.position == .changed(revision: 9))
        #expect(Array(part.page.runs.keys) == [fixture.looks])
    }

    @Test func `an empty store has an empty day`() async throws {
        let flows = try await FlowsDatabase.make(withGraph: false)
        let store = FlowStore(database: flows.database)
        try await store.scrubFarEnds(of: Made.unrelated)
        let part = try await store.day(from: Self.start, after: nil, limit: 100)
        #expect(part.page.records.isEmpty && !part.hasMore)
        #expect(part.position == .changed(revision: 0))
        #expect(part.frame == FlowDayFrame(
            runs: [], runsOfThisStart: [], longestIntervals: [:], gaps: [], unreadable: 0, earliestRun: nil,
            sessions: FlowSessionPage(sessions: [], unreadable: 0, isCut: false), lastErased: nil, clockAhead: 0
        ))
    }

    // MARK: - In parts

    /// A tenth of a second has no exact value, and one that was read back has another last bit than was stored.
    @Test func `parts of one connection miss none and give none twice`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let moments = [100.1, 100.1, 100.1, 100.2, 100.3, 100.3, 100.7, 101.1]
        for (index, moment) in moments.enumerated() {
            try await fixture.write(Self.flow(UInt8(index + 1), moment, to: nil).opened(fixture.looks))
        }
        var (position, read): (FlowDayPosition?, [UInt8]) = (nil, [])
        var parts = 0
        repeat {
            let part = try await fixture.store.day(from: Self.start, after: position, limit: 1)
            read += Self.numbers(part.page.records)
            (position, parts) = (part.position, parts + 1)
            #expect(part.hasMore == (parts < moments.count))
        } while parts < moments.count
        #expect(read == [1, 2, 3, 4, 5, 6, 7, 8])
        #expect(position == .changed(revision: 8))
    }

    @Test func `what changed while the day was read comes at its end, once`() async throws {
        let fixture = try await FlowStoreFixture.make()
        for number in UInt8(1) ... 4 {
            try await fixture.write(Self.flow(number, 100 + Double(number), to: nil).opened(fixture.looks))
        }
        let first = try await fixture.store.day(from: Self.start, after: nil, limit: 2)
        #expect(Self.numbers(first.page.records) == [1, 2] && first.hasMore)
        // One that was read ends, one that was not read yet does too, and one is stored that was seen before both.
        try await fixture.write(
            Self.flow(1, 101, to: 110).updated(), Self.flow(4, 104, to: 110).updated(),
            Self.flow(5, 100.5, to: nil).opened(fixture.looks)
        )
        let second = try await fixture.store.day(from: Self.start, after: first.position, limit: 2)
        #expect(Self.numbers(second.page.records) == [3, 4])
        #expect(second.page.records.map(\.facts.end?.time) == [nil, Made.time(110)])
        #expect(second.position == .changed(revision: 4) && second.hasMore)
        let third = try await fixture.store.day(from: Self.start, after: second.position, limit: 10)
        #expect(Self.numbers(third.page.records) == [1, 4, 5])
        #expect(third.page.records.dropFirst().first == second.page.records.last, "it says the same again")
        #expect(third.position == .changed(revision: 7) && !third.hasMore)
        let nothing = try await fixture.store.day(from: Self.start, after: third.position, limit: 10)
        #expect(nothing.page.records.isEmpty && !nothing.hasMore && nothing.position == third.position)
    }

    /// Between two parts connections begin, end and change, early ones are stored late, and the store's clock is
    /// corrected, which moves some out of the day and others into it.
    @Test(.serialized, arguments: UInt64(1) ... 25)
    func `a day read in parts while it changes comes out as it is stored`(seed: UInt64) async throws {
        var random = SeededGenerator(state: seed)
        let fixture = try await FlowStoreFixture.make()
        var world = ChangingDay(fixture: fixture)
        for _ in 0 ..< 30 {
            try await world.change(using: &random)
        }
        var (position, latest): (FlowDayPosition?, [ConnectionID: FlowRecord]) = (nil, [:])
        var (steps, hasMore) = (0, true)
        while hasMore {
            steps += 1
            try #require(steps < 200, "it comes to an end once nothing changes")
            let part = try await fixture.store.day(
                from: Self.start, after: position, limit: Int.random(in: 1 ... 6, using: &random)
            )
            for record in part.page.records {
                latest[record.facts.connection] = record
            }
            (position, hasMore) = (part.position, part.hasMore)
            if steps < 25, Int.random(in: 0 ..< 3, using: &random) > 0 {
                try await world.change(using: &random)
                hasMore = true
            }
        }
        let stored = try await fixture.store.changes(after: 0, limit: .max).records
        let isOfDay = { (record: FlowRecord) in
            record.facts.firstSeen >= Self.start || record.facts.end.map { $0.time >= Self.start } ?? true
        }
        let day = stored.filter(isOfDay)
        #expect(!day.isEmpty && day.count < stored.count)
        #expect(Set(latest.values.filter(isOfDay)) == Set(day))
    }

    // MARK: - What else is of the day

    @Test func `the frame says when Sight was looking on the day, and how`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let runs: [(started: Double, ended: Double?)] = [(10, 60), (70, 130), (140, nil)]
        var ids: [FlowRunID] = []
        for (started, ended) in runs {
            let run = try FlowRun(
                capabilities: .sampling, started: Made.time(started), streamOffset: 0, offsetSettled: true
            )
            try await ids.append(fixture.store.openRun(run))
            guard let ended, let id = ids.last else { continue }
            try await fixture.store.write(FlowBatch(runs: [FlowRunProgress(
                run: id, of: run, readThrough: Made.time(ended), latestLook: nil, ended: Made.time(ended)
            )]))
        }
        // The day begins in the second of these minutes.
        for (run, minute, seconds) in [(1, 0, 60), (1, 1, 5), (1, 2, 1), (2, 2, 1)] {
            let none = try CountReading(latest: .known(0), maximum: 0)
            try await fixture.store.write(FlowBatch(coverage: [CoverageReading(
                run: ids[run], minute: Made.minute + Int64(minute * 60), interval: .seconds(seconds), state: .looking,
                unreadable: none, overLimit: none, processesOverLimit: .known(0)
            )]))
        }
        let gaps = try [(60.0, 100.0), (60, 100.5), (130, 140)].map { from, to in
            try FlowGap(source: .sampling, stream: .connections, gap: #require(ObservationGap(
                from: Made.time(from), to: Made.time(to), reason: to == 100 ? .fellBehind : .notRunning
            )))
        }
        try await fixture.store.write(FlowBatch(gaps: gaps))
        let frame = try await fixture.store.frame(ofDayFrom: Self.start)
        #expect(frame.runs.map(\.id) == [fixture.looks, fixture.exact, ids[1], ids[2]])
        #expect(frame.runsOfThisStart.isEmpty, "store time took no step here, so each may be an earlier start's")
        #expect(frame.longestIntervals == [ids[1]: .seconds(5), ids[2]: .seconds(1)])
        #expect(frame.gaps == gaps.dropFirst().map(FlowGapRecord.init))
        #expect(frame.unreadable == 0)
        #expect(frame.earliestRun == Made.time(0), "of any day")
        #expect(frame.lastErased == nil)
        #expect(try await fixture.store.day(from: Self.start, after: nil, limit: 1).frame == frame)
    }

    @Test func `the frame has the day's sessions and the last erase`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.eraseActivity(at: Made.time(20))
        let sessions = [
            MadeSession(root: Made.root(1), firstSeen: 30, end: (50, 60)),
            MadeSession(root: Made.root(2), firstSeen: 40, end: (90, 100)),
            MadeSession(root: Made.root(3), firstSeen: 35), MadeSession(root: Made.root(4), firstSeen: 150),
        ]
        try await fixture.store.write(FlowBatch(sessions: sessions.map { try $0.session() }))
        let frame = try await fixture.store.frame(ofDayFrom: Self.start)
        #expect(frame.sessions.sessions.map(\.session.root.process.pid) == [4, 2, 3])
        #expect(frame.sessions.unreadable == 0 && !frame.sessions.isCut)
        #expect(frame.lastErased == Made.time(20))
        #expect(frame.runs.isEmpty && frame.earliestRun == nil, "nothing from before the erase is known")
    }

    @Test func `a run or a gap that cannot be read is counted, and one with a later reason is given`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let gap = try #require(ObservationGap(from: Made.time(110), to: Made.time(120), reason: .fellBehind))
        let streams = [FlowStream.connections, .processes]
        try await fixture.store.write(FlowBatch(gaps: streams.map {
            try FlowGap(source: .sampling, stream: $0, gap: gap)
        }))
        try await fixture.damage("UPDATE flow_gap SET reason = 12 WHERE stream = 0")
        try await fixture.damage("UPDATE flow_gap SET start = finish + 5 WHERE stream = 1")
        let first = try await fixture.store.frame(ofDayFrom: Self.start)
        #expect(first.unreadable == 1, "the gap that ends before it starts")
        #expect(first.gaps.map(\.reason) == [.unknown(.notReported)])
        try await fixture.damage("UPDATE flow_run SET scope = 2 WHERE id = \(fixture.exact.rawValue)")
        let second = try await fixture.store.frame(ofDayFrom: Self.start)
        #expect(second.unreadable == 2, "the run too")
        #expect(second.runs.map(\.id) == [fixture.looks] && second.gaps == first.gaps)
    }

    /// A day begins with a minute, wherever the person is. The one before it is not of the day.
    @Test func `the minute that ends as the day begins says nothing of the day`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let none = try CountReading(latest: .known(0), maximum: 0)
        for (minute, seconds) in [(0, 60), (1, 5)] {
            try await fixture.store.write(FlowBatch(coverage: [CoverageReading(
                run: fixture.looks, minute: Made.minute + Int64(minute * 60), interval: .seconds(seconds),
                state: .looking, unreadable: none, overLimit: none, processesOverLimit: .known(0)
            )]))
        }
        let longest = { (start: Double) in
            try await fixture.store.frame(ofDayFrom: Made.time(start)).longestIntervals[fixture.looks]
        }
        #expect(try await longest(59) == .seconds(60))
        #expect(try await longest(60) == .seconds(5))
    }

    @Test func `a day of more than two thousand sessions has the latest, and says that it is cut`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let numbers = Array(Int32(1) ... 2001)
        let sessions = try numbers.map { try MadeSession(root: Made.root($0), firstSeen: 100 + Double($0)).session() }
        try await fixture.store.write(FlowBatch(sessions: Array(sessions.dropLast())))
        let whole = try await fixture.store.frame(ofDayFrom: Self.start).sessions
        #expect(whole.sessions.count == 2000 && !whole.isCut)
        try await fixture.store.write(FlowBatch(sessions: sessions.suffix(1)))
        let cut = try await fixture.store.frame(ofDayFrom: Self.start).sessions
        #expect(cut.sessions.map(\.session.root.process.pid) == numbers.dropFirst().reversed())
        #expect(cut.isCut && cut.unreadable == 0)
    }

    /// What says nowhere where anything connected is there for a page that must not show past connections.
    @Test func `the frame is given while the connections are not`() async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.write(Self.flow(1, 120, to: nil).opened(fixture.looks))
        let frame = try await fixture.store.frame(ofDayFrom: Self.start)
        #expect(frame.runs.map(\.id) == [fixture.looks, fixture.exact])
        let reopened = FlowStore(database: fixture.flows.database)
        await #expect(throws: FlowReadError.clearing(.underWay)) {
            _ = try await reopened.day(from: Self.start, after: nil, limit: 10)
        }
        #expect(try await reopened.frame(ofDayFrom: Self.start) == frame)
    }

    // MARK: - What it costs

    /// Only the first part of a day goes through what is from before it, and none sorts what it finds.
    @Test func `a day is read along the order of first sighting`() async throws {
        let fixture = try await FlowsDatabase.make()
        let plan = try await fixture.pool.read { connection in
            let explained = try connection.makeStatement(sql: "EXPLAIN QUERY PLAN " + StoreSQL.flowsOfDay)
            explained.setUncheckedArguments([])
            return try Row.fetchAll(explained).map { $0["detail"] as String }
        }
        #expect(plan == ["SEARCH flow USING INDEX flow_first_seen (first_seen>?)"])
    }
}

/// A day whose connections change one at a time, as chance has it.
private struct ChangingDay {
    let fixture: FlowStoreFixture
    private var flows: [MadeFlow] = []

    init(fixture: FlowStoreFixture) {
        self.fixture = fixture
    }

    mutating func change(using random: inout SeededGenerator) async throws {
        let open = flows.indices.filter { flows[$0].end == nil }
        switch Int.random(in: 0 ..< 10, using: &random) {
        case 0 ..< 5:
            var flow = try MadeFlow.seen(
                UInt8(flows.count + 1), at: Double(Int.random(in: 0 ..< 800, using: &random)) / 4
            )
            if Bool.random(using: &random) {
                try flow.finish(after: Double(Int.random(in: 0 ..< 200, using: &random)) / 4)
            }
            flows.append(flow)
            try await fixture.write(flow.opened(fixture.looks))
        case 5 ..< 9:
            guard let index = open.randomElement(using: &random) else { return }
            if Bool.random(using: &random) {
                try flows[index].finish(after: Double(Int.random(in: 0 ..< 200, using: &random)) / 4)
            }
            try await fixture.write(flows[index].updated())
        default:
            try await correct(by: [-40, -7, 7, 40].randomElement(using: &random) ?? 7)
        }
    }

    /// Moves everything that is stored from 60 on.
    private mutating func correct(by seconds: Double) async throws {
        let (from, through) = (Made.time(60).stored, Made.time(100_000).stored)
        try await fixture.flows.pool.write { connection in
            try StoreTimeMove(StoreTimeStretch(from: from, through: through), by: seconds).run(connection)
        }
        for index in flows.indices {
            try flows[index].move(from: 60, by: seconds)
        }
    }
}

private extension MadeFlow {
    /// Ends it some time after its first sighting.
    mutating func finish(after seconds: Double) throws {
        end = try FlowEnd(time: Made.time(firstSeen + seconds), isExact: false, isInsideGap: false)
    }

    /// What a correction does to it, so that the next record of it fits what is stored.
    mutating func move(from moment: Double, by seconds: Double) throws {
        let ended = end.map { $0.time.timeIntervalSince(Made.time(0)) }
        firstSeen += firstSeen >= moment ? seconds : 0
        lastSeen = max(lastSeen + (lastSeen >= moment ? seconds : 0), firstSeen)
        if let ended {
            let moved = max(ended + (ended >= moment ? seconds : 0), lastSeen)
            end = try FlowEnd(time: Made.time(moved), isExact: false, isInsideGap: false)
        }
    }
}
