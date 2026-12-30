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

/// Nothing is stored of the agents that run in another person's login (store.md §15.12), and no page is told of one but
/// how many run: with the pipeline's core over a real file, and in the second half with the real session engine.
@Suite(.timeLimit(.minutes(25)))
struct StoredAccountsTests {
    private static let days = UInt64(0) ..< 40

    // MARK: - Two equal files

    /// The two files differ in nothing but the numbers the store draws at random.
    @Test(.serialized, arguments: days)
    func `a day with another login's agents is stored as the same day without them`(seed: UInt64) async throws {
        let day = AccountDay(seed: seed)
        let (with, without) = try await (day.stored(withTheirs: true), day.stored(withTheirs: false))
        #expect(with.differences(from: without) == [])
        #expect(without.count("session") == day.agents.count { !$0.isTheirs })
        #expect(without.count("actor") == 1)
    }

    /// The days are worth something only if what may go wrong is in them.
    @Test func `between them the days have what they are for`() {
        let days = Self.days.map { AccountDay(seed: $0) }
        #expect(days.count { $0.agents.contains(where: \.isTheirs) } == days.count)
        #expect(days.count { $0.agents.contains(where: \.isKnownLate) } > 20, "a row of it was written")
        #expect(days.count { day in
            day.agents.contains { !$0.isTheirs && $0.outer.map { day.agents[$0].isTheirs } == true }
        } > 15, "one of the person's was started inside one of theirs")
        #expect(days.count { day in
            day.agents.contains { agent in agent.isTheirs && day.stops.contains { agent.runs(at: $0.at) } }
        } > 15, "one of theirs ran while Sight stopped")
    }

    // MARK: - What a page is told

    /// Sight and its engine, with a page that reads the day.
    private struct Life {
        let flows: FlowsDatabase
        var bench: StoreBench
        var seam: SessionSeam<ToldRecognizer>
        var page: ToldPage

        /// Sight starts at 100 while some agents run.
        init(_ agents: ToldLife.Agent...) async throws {
            try await self.init(agents, over: FlowsDatabase.make(withGraph: false), at: 100)
        }

        private init(_ agents: [ToldLife.Agent], over flows: FlowsDatabase, at now: Double) async throws {
            self.flows = flows
            let store = FlowStore(database: flows.database, clock: HandClock())
            bench = StoreBench(store, [], at: now)
            seam = try ToldLife.seam(of: agents, ToldRecognizer(.empty, answers: [ToldLife.signature: .agent]), now)
            seam.apply(.firstPassEnded(StoreBench.streamTime(now)))
            seam.settle()
            bench.seam = seam
            await bench.subscribe(sessions: seam.snapshot().sessions)
            seam.subscribe(1)
            while seam.next(for: 1) != nil {}
            let names = DayNames(agents: [], browsers: PipelineProgram.browsers)
            page = ToldPage(StoredDays(store: store, sources: [.sampling], names: names) { _ in Made.time(0) })
        }

        /// Sight stops with no notice, and starts again some seconds later. It has found some agents by then.
        mutating func crash(for seconds: Double, finding agents: ToldLife.Agent...) async throws {
            self = try await Life(agents, over: flows, at: bench.now + seconds)
        }

        /// The provider tells the engine something, and the engine the pipeline.
        mutating func tell(_ events: ProcessEvent...) {
            events.forEach { seam.apply($0) }
            seam.settle()
            bench.seam = seam
            while let event = seam.next(for: 1) {
                bench.core.take(event, at: bench.moment)
            }
        }

        /// Half a minute goes by, all is written, and the page reads.
        mutating func read() async throws -> (telling: DayTelling, going: SessionsGoingOn) {
            for _ in 0 ..< 6 {
                await bench.pass(5)
                await bench.endLook()
            }
            await bench.commit()
            try await page.read(at: Made.time(bench.now))
            let telling = try #require(page.telling)
            return await (telling, telling.sessionsGoingOn(in: seam.snapshot()))
        }

        func pids(_ column: String = "root_pid", of table: String = "session") async throws -> [[String]] {
            try await FlowStoreFixture.rows("SELECT \(column) FROM \(table) ORDER BY 1", in: flows.database)
        }

        /// How the one session that is stored ended.
        func end() async throws -> FlowSessionEnd? {
            let page = try await bench.store.sessions(during: Made.time(0) ..< Made.time(100_000), limit: 2)
            #expect(page.sessions.count == 1)
            return page.sessions.first?.session.end
        }
    }

    /// An agent that started at some second, and its tool right after it. The kernel says so by the Mac's clock, not by
    /// the looks'.
    private static func agent(_ pid: Int32, at second: Double, as owner: UInt32) -> ToldLife.Agent {
        let start = second + Made.time(0).timeIntervalSince(StoreBench.streamTime(0))
        return ToldLife.Agent(
            root: ToldLife.key(pid, startedAt: start), tool: ToldLife.key(pid + 1, startedAt: start + 0.5),
            path: "/opt/example/bin/agent-\(pid)", owner: owner
        )
    }

    /// Those that ran before Sight, and those that began since, of the person, of root and of another login.
    @Test func `an agent of another login is counted, and is nowhere else in the day`() async throws {
        var life = try await Life(
            Self.agent(4000, at: 10, as: 501), Self.agent(4100, at: 10, as: 0), Self.agent(4200, at: 10, as: 502)
        )
        _ = try await life.read()
        let now = life.bench.now
        for (pid, owner) in [(Int32(4300), UInt32(501)), (4400, 0), (4500, 502)] {
            for record in ToldLife.records(of: Self.agent(pid, at: now - 1, as: owner), now) {
                life.tell(.appeared(record))
            }
        }
        let (telling, going) = try await life.read()
        #expect(try await life.pids() == [["4000"], ["4100"], ["4300"], ["4400"]])
        #expect(telling.begun.count == 2 && telling.sessions.browsers.isEmpty)
        #expect(going.sessions.map { $0.map(\.subject.account) } == .known([.person, .person, .person, .person]))
        #expect(going.inOtherAccounts == 2 && going.notStored == 0 && !going.isNone)
    }

    /// The page was open all along, and told of it by then. Once it is over, none runs.
    @Test func `one found to be another login's is taken from the day`() async throws {
        var life = try await Life()
        #expect(try await life.read().going.isNone)
        let records = ToldLife.records(of: Self.agent(4000, at: life.bench.now - 1, as: 0), life.bench.now)
        records.forEach { life.tell(.appeared($0)) }
        let before = try await life.read()
        #expect(before.telling.begun.count == 1 && before.going.sessions.map(\.count) == .known(1))

        var root = try #require(records.first)
        root.ownerUserID = .known(502)
        root.lastSeen = StoreBench.streamTime(life.bench.now)
        life.tell(.changed(root))
        let after = try await life.read()
        #expect(after.telling.begun.isEmpty && after.telling.sessions.browsers.isEmpty)
        #expect(after.going.sessions == .known([]) && after.going.inOtherAccounts == 1 && !after.going.isNone)
        #expect(try await life.pids().isEmpty)
        #expect(try await life.pids("name", of: "actor").isEmpty)

        for var record in records {
            record.exit = ProcessExit(time: StoreBench.streamTime(life.bench.now), isExact: false)
            life.tell(.exited(record))
        }
        #expect(try await life.read().going.isNone)
    }

    /// What stays (store.md §15.12): a program that their agent starts as the person connects as the person, and the
    /// connection says who made it.
    @Test func `a connection of the person's made in one of theirs is told, and no more of it`() async throws {
        var theirs = Self.agent(4000, at: 10, as: 502)
        theirs.toolOwner = 501
        var life = try await Life(theirs)
        await life.bench.appear(PipelineFlow(1, of: theirs.tool, at: life.bench.now))
        let (telling, going) = try await life.read()
        let told = try #require(life.page.inputs.lazy.compactMap { input -> ConnectionActivity? in
            guard case let .connection(record) = input else { return nil }
            return record
        }.first)
        #expect(told.subject.session != nil && told.subject.account == .person)
        #expect(going.sessions == .known([]) && going.inOtherAccounts == 1 && !going.isNone)
        #expect(telling.begun.isEmpty)
        let row = try await life.pids("root_pid, project_unknown, host_unknown, first_seen_is_start")
        #expect(row == [["4000", "2", "2", "0"]])
    }

    /// Nothing is written of their session, its end included. So the row that stays has none until a start of Sight
    /// finds it over, and that says no more than what is so: it ended some time between the connection and the start.
    @Test func `the row that a connection leaves of one of theirs has no end that is not so`() async throws {
        var theirs = Self.agent(4000, at: 10, as: 502)
        theirs.toolOwner = 501
        var life = try await Life(theirs)
        await life.bench.appear(PipelineFlow(1, of: theirs.tool, at: 100))
        _ = try await life.read()
        #expect(try await life.end() == nil)

        // It goes on, and a start hears of it only after its opening.
        try await life.crash(for: 60)
        await life.bench.commit()
        #expect(try await life.end() == FlowSessionEnd(
            lastSeen: Made.time(100), foundGone: Made.time(190), isExact: false
        ))
        let records = ToldLife.records(of: theirs, life.bench.now)
        records.forEach { life.tell(.appeared($0)) }
        _ = try await life.read()
        #expect(try await life.end() == nil, "it does go on")

        // It is over soon after, and Sight looks for an hour more.
        for var record in records {
            record.exit = ProcessExit(time: StoreBench.streamTime(life.bench.now), isExact: false)
            life.tell(.exited(record))
        }
        for _ in 0 ..< 120 {
            _ = try await life.read()
        }
        #expect(try await life.end() == nil)
        let (stopped, wasOver) = (life.bench.now, Made.time(220))
        for _ in 0 ..< 2 {
            try await life.crash(for: 1000)
            _ = try await life.read()
            let end = try #require(try await life.end())
            #expect(end.lastSeen <= wasOver && end.foundGone == Made.time(stopped + 1000) && !end.isExact)
        }
    }
}
