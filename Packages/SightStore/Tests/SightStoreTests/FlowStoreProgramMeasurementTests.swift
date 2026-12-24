// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightFlows
@testable import SightStore
import Testing

/// How long the writer is held where a program with thirty days stored turns out to be a browser's, and what the search
/// costs that finds nothing, in a file of about 1 GB and in one of about 4 GB. It takes up to an hour and room for
/// 20 GB, and runs only when asked for:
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
