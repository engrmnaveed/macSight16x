// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// How long the writer is held where a program, or an agent's sessions, with thirty days stored turn out to be a
/// browser's, and what the search costs that finds nothing, in a file of about 1 GB and in one of about 4 GB. It takes
/// up to an hour and room for 20 GB, and runs only when asked for:
///
///     SIGHT_MEASURE=flow-programs swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightStore --filter FlowStoreProgramMeasurementTests
///
/// It prints the figures recorded in docs/engineering/store.md §15.8.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "flow-programs"))
struct FlowStoreProgramMeasurementTests {
    /// A list that nothing stored is on.
    private static let nobody = BrowserList(
        bundlePaths: [ObservedString("/Applications/Browser.app")],
        signatures: [BrowserSignature(
            teamIdentifier: "BROWSERTEAM", signingIdentifier: "com.example.browser.helper",
            programName: "browser-helper"
        )]
    )

    /// Two in three of the programs that connect for macOS.
    private static let programs = BrowserList(bundlePaths: [], signatures: (0 ..< 300).filter { $0 % 30 < 20 }.map {
        BrowserSignature(
            teamIdentifier: "EXAMPLE123", signingIdentifier: "com.example.tool-\($0)", programName: "tool-\($0)"
        )
    })

    @Test(.timeLimit(.minutes(60)), arguments: [1, 4])
    func `an app that joins the list, with thirty days stored`(times: Int) async throws {
        let flows = try await Self.history(times, .oneApp)
        try await Self.search(for: Self.nobody, "that finds nothing", in: flows)
        let app = BrowserList(bundlePaths: [ObservedString("/Applications/Example 6.app")], signatures: [])
        try await Self.clear("an app", in: flows) { try $0.run(app) }
    }

    /// Where a team signs the browser each process is asked about: once all of the app's 180,000 are its own, and once
    /// one program in three is somebody else's. What each start does after that is measured too. The search is as dear
    /// as it gets, since every program of that history would be the browser's had it started one.
    @Test(.timeLimit(.minutes(60)), arguments: [false, true])
    func `an app with a known signer that joins the list, with thirty days stored`(isShared: Bool) async throws {
        let flows = try await Self.history(1, .oneApp)
        if isShared {
            try await flows.pool.write { connection in
                try connection.execute(sql: "UPDATE process SET team_id = 'EXAMPLETM2' WHERE id % 3 = 0")
            }
        }
        let app = BrowserList(
            bundlePaths: [ObservedString("/Applications/Example 6.app")], signer: .team("EXAMPLE123"), signatures: []
        )
        let what = isShared ? "two in three of an app's programs" : "an app by its signer"
        try await Self.clear(what, in: flows) { try $0.run(app) }
        try await Self.search(for: app, "for \(what), once cleared", in: flows)
        var again = Spending()
        let left = try await again.measure {
            try await flows.pool.write { connection in
                var scrub = try FlowScrub(connection, classifier: MadeServices.classifier, room: DiskRoom { nil })
                return try scrub.run(app)
            }
        }
        StoreMeasurementTests.report("\(what), \(left) left for the next start: \(again); load \(Spending.load)")
    }

    /// Each of the 33 apps of that history made 909 connections a day.
    @Test(.timeLimit(.minutes(60)))
    func `an app with a thousand connections a day that joins the list`() async throws {
        let flows = try await Self.history(1, .apps)
        let app = BrowserList(bundlePaths: [ObservedString("/Applications/Example 8.app")], signatures: [])
        try await Self.clear("an app of a thousand a day", in: flows) { try $0.run(app) }
    }

    @Test(.timeLimit(.minutes(60)), arguments: [1, 4])
    func `programs that connected for macOS, with thirty days stored`(times: Int) async throws {
        let flows = try await Self.history(times, .system)
        try await Self.search(for: Self.programs, "that finds them", in: flows)
        try await Self.clear("two in three of macOS's programs", in: flows) { try $0.runPrograms(Self.programs) }
        try await Self.search(for: Self.programs, "once they are cleared", in: flows)
    }

    /// One in fifty of the sessions, those of one program, and then one in five, all that an agent has. The search is
    /// the dearest once they are cleared: nothing it meets ends it early.
    @Test(.timeLimit(.minutes(60)), arguments: [1, 4])
    func `sessions of agents whose programs join the list, with thirty days stored`(times: Int) async throws {
        let flows = try await Self.history(times, .apps)
        try await Self.searchSessions(of: Self.nobody, "that finds none", in: flows)
        for (what, list) in [("one program's sessions", Self.agents(each: 50)), ("an agent's", Self.agents(each: 5))] {
            try await Self.searchSessions(of: list, "for \(what)", in: flows)
            try await Self.clear(what, in: flows) { try $0.runSessions(list) }
            try await Self.searchSessions(of: list, "for \(what), once cleared", in: flows)
        }
    }

    /// Nothing names them, so that what may is searched to its end. The pipeline has one of them taken back in a batch.
    @Test(.timeLimit(.minutes(60)))
    func `sessions found to run in another login, with thirty days stored`() async throws {
        let flows = try await Self.history(1, .apps)
        let store = FlowStore(database: flows.database, clock: HandClock())
        try await store.scrubFarEnds(of: Self.nobody)
        for count in [1, 1, 1, 20] {
            let roots = (0 ..< Int32(count)).map { Made.root(90000 + $0, agent: "their-agent") }
            try await store.write(FlowBatch(sessions: roots.map { try MadeSession(root: $0).session() }))
            var hold = Spending()
            try await hold.measure { try await store.write(FlowBatch(sessionsNotKept: roots)) }
            StoreMeasurementTests.report("taken back in one batch, \(count): \(hold); load \(Spending.load)")
        }
    }

    /// The programs of one in so many of the sessions.
    private static func agents(each step: Int) -> BrowserList {
        BrowserList(bundlePaths: [], signatures: stride(from: 0, to: 50, by: step).map {
            BrowserSignature(
                teamIdentifier: "EXAMPLE123", signingIdentifier: "com.example.agent-\($0)", programName: ""
            )
        })
    }

    private static func searchSessions(
        of browsers: BrowserList,
        _ what: String,
        in flows: FlowsDatabase
    ) async throws {
        var spent = Spending()
        var isAny = false
        for _ in 0 ..< 3 {
            isAny = try await spent.measure {
                try await flows.pool.read { try FlowBrowserSessions.areAnyLeft(of: browsers, in: $0) }
            }
        }
        let left = isAny ? "some" : "none"
        StoreMeasurementTests.report("a search \(what), \(left) left: \(spent); load \(Spending.load)")
    }

    private static func history(_ times: Int, _ others: FullHistory.Others) async throws -> FlowsDatabase {
        let flows = try await FlowsDatabase.make(withGraph: false)
        try FullHistory(times: times, others: others).write(into: flows)
        let size = try StoreMeasurementTests.size(flows.database.url)
        StoreMeasurementTests.report("== \(times * 100_000) connections a day, a file of \(size) bytes")
        return flows
    }

    private static func search(for browsers: BrowserList, _ what: String, in flows: FlowsDatabase) async throws {
        var spent = Spending()
        var count = 0
        for _ in 0 ..< 3 {
            count = try await spent.measure {
                try await flows.pool.read { try FlowBrowserPrograms.processes(of: browsers, in: $0).count }
            }
        }
        StoreMeasurementTests.report("a search \(what), \(count) processes: \(spent); load \(Spending.load)")
    }

    private static func clear(
        _ what: String,
        in flows: FlowsDatabase,
        _ work: @escaping @Sendable (inout FlowScrub) throws -> Int
    ) async throws {
        func scrub(_ room: DiskRoom) async throws -> Int {
            try await flows.pool.write { connection in
                var scrub = try FlowScrub(connection, classifier: MadeServices.classifier, room: room)
                return try work(&scrub)
            }
        }
        var (refusal, hold, emptying) = (Spending(), Spending(), Spending())
        let (refused, most) = try await MemoryPeak.during {
            try await refusal.measure {
                await #expect(throws: NoRoom.self) { try await scrub(DiskRoom { 0 }) }
            }
        }
        let alone = try StoreMeasurementTests.size(flows.database.url)
        StoreMeasurementTests.report("""
        \(what): asks for \(refused?.needed ?? 0) bytes beside a file of \(alone), said in \(refusal); memory \(most)
        """)
        let (cleared, memory) = try await MemoryPeak.during {
            try await hold.measure { try await scrub(DiskRoom { nil }) }
        }
        let size = try StoreMeasurementTests.size(flows.database.url)
        try await emptying.measure {
            _ = try await flows.pool.barrierWriteWithoutTransaction(SightDatabase.truncateWAL)
        }
        StoreMeasurementTests.report("""
        \(what), \(cleared) connections: \(hold); memory \(memory); \
        \(size) bytes with the log, emptied in \(emptying); load \(Spending.load)
        """)
    }
}
