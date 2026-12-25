// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightStore
import Testing

/// The order in which a live start takes its steps, and what is not started once one of them does not do what it is
/// asked (docs/engineering/architecture.md §17). Nothing of this Mac is looked at: the parts are made up.
@Suite(.timeLimit(.minutes(5)), .givesUpWithItsTime)
struct LiveWiringStartTests {
    /// Every step of a start, in its order.
    private static let order: [ScriptedParts.Step] = [
        .takePlace, .openStore, .readLists, .startFlowTime, .startSampler, .startSessions, .startPipeline,
        .readDays, .waitUntilOpen,
    ]

    /// The same with its end: the pages are told that there is something to read.
    private static let whole = order + [.tellPages]

    // MARK: The order

    @Test func `nothing is asked of the parts until the start`() async {
        let parts = ScriptedParts()
        let wiring = LiveWiring(parts: parts)
        #expect(await wiring.standing == .notStarted)
        #expect(parts.asked == [])
    }

    @Test func `the steps are taken in this order, each once`() async {
        let parts = ScriptedParts()
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        #expect(parts.askedBeforeMinutes == Self.whole)
        #expect(parts.madeFrom == [.readLists, .openStore, .startFlowTime, .startSampler, .startSessions])
        #expect(await wiring.standing == .recording)
    }

    /// The compiler holds that a step has what it needs. This holds the rest: a step that takes minutes is waited for,
    /// also where the next one does not need what it gives.
    @Test(arguments: order)
    func `no step is taken before the one ahead of it is done`(step: ScriptedParts.Step) async throws {
        let parts = ScriptedParts()
        parts.hold(step)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(step)
        // A step that did not wait would be asked for while this one stands.
        await letOthersRun()
        let index = try #require(Self.order.firstIndex(of: step))
        #expect(parts.asked == Array(Self.order[...index]))
        #expect(await wiring.standing == (step == .waitUntilOpen ? .opening : .starting))
        parts.letGo(step)
        await start.value
        #expect(parts.askedBeforeMinutes == Self.whole)
        #expect(await wiring.standing == .recording)
    }

    @Test func `a second start does nothing, also while the first is under way`() async {
        let parts = ScriptedParts()
        parts.hold(.openStore)
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        await parts.reached(.openStore)
        await wiring.start()
        #expect(await wiring.standing == .starting)
        parts.letGo(.openStore)
        await start.value
        await wiring.start()
        #expect(parts.askedBeforeMinutes == Self.whole)
    }

    /// The minutes in which the database opens are minutes in which Sight ran and did not look. The store can say so
    /// only if it is told the moment before them.
    @Test func `the app's start is the moment before the first step, however long the database takes`() async {
        let parts = ScriptedParts()
        parts.clock.pass(.seconds(3))
        for step in [ScriptedParts.Step.takePlace, .openStore] {
            parts.hold(step)
        }
        let wiring = LiveWiring(parts: parts)
        let start = Task { await wiring.start() }
        for step in [ScriptedParts.Step.takePlace, .openStore] {
            await parts.reached(step)
            parts.clock.pass(.seconds(240))
            parts.letGo(step)
        }
        await start.value
        #expect(parts.appStarted == .seconds(3))
    }

    // MARK: A step that does not do what it is asked

    /// Each of the ways a start can end early, with the last step that is still asked for.
    @Test(arguments: [
        (ScriptedParts.Step.takePlace, ScriptedParts.Refusal.none, LiveStanding.secondCopy),
        (.takePlace, .error, .storeNotOpen),
        (.openStore, .error, .storeNotOpen),
        (.startFlowTime, .error, .storeNotOpen),
    ])
    func `nothing is started after a step that failed, and what the person is told says which it was`(
        step: ScriptedParts.Step, refusal: ScriptedParts.Refusal, ends: LiveStanding
    ) async throws {
        let parts = ScriptedParts()
        parts.refuse(step, with: refusal)
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        let index = try #require(Self.order.firstIndex(of: step))
        #expect(parts.askedBeforeMinutes == Array(Self.order[...index]))
        #expect(await wiring.standing == ends)
        // Another copy that is opened meanwhile stays second: this one can have the database open, or half open.
        #expect(await (wiring.started.place != nil) == (refusal == .none || step != .takePlace))
        // It is not tried again by itself, nor when it is asked for again.
        await wiring.start()
        #expect(parts.askedBeforeMinutes == Array(Self.order[...index]))
    }

    /// Nobody could tell a browser then, and where one connects is never stored. The vitals need no list.
    @Test func `without the lists the database opens for the vitals, and nothing that looks is started`() async {
        let parts = ScriptedParts()
        parts.refuse(.readLists, with: .none)
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        #expect(parts.askedBeforeMinutes == [.takePlace, .openStore, .readLists])
        #expect(await wiring.standing == .noLists)
        #expect(await wiring.started.store?.step == .openStore)
    }

    /// The other half: everything is started, and the store does not come to know this start's runs.
    @Test func `a pipeline that does not open its runs within ten minutes is said by itself`() async {
        let parts = ScriptedParts()
        parts.refuse(.waitUntilOpen, with: .none)
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        #expect(parts.askedBeforeMinutes == Self.whole)
        #expect(parts.openingLimit == .seconds(600))
        #expect(await wiring.standing == .pipelineNotOpen)
        #expect(await wiring.started.pipeline != nil)
    }

    // MARK: A second copy

    /// Two copies that both open the file can do more than store everything twice: what one of them marks as owed the
    /// other may take for done. So the second one leaves every file of the first as it is, byte for byte.
    @Test func `a start that finds another copy open leaves that copy's files untouched`() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-wiring-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = folder.appending(path: "Sight.sqlite")
        let first = try OpenCopy(beside: database)
        let record = try await MetricsStore.open(at: database)
        try #require(first.mayRecord)
        let before = try Self.files(in: folder)
        try #require(before.count > 1)

        let parts = Self.overFiles(at: database)
        let wiring = LiveWiring(parts: parts)
        await wiring.start()
        #expect(await wiring.standing == .secondCopy)
        #expect(parts.asked == [.takePlace])
        #expect(try Self.files(in: folder) == before)
        await record.close()
    }

    /// That the test above would see it: the same parts over a folder that no other copy has.
    @Test func `a start that is alone opens the database there`() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-wiring-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let wiring = LiveWiring(parts: Self.overFiles(at: folder.appending(path: "Sight.sqlite")))
        await wiring.start()
        #expect(await wiring.standing == .recording)
        #expect(try Self.files(in: folder).keys.contains("Sight.sqlite"))
        let record = try #require(await wiring.started.store?.holding as? MetricsStore)
        await record.close()
    }

    /// An uninstall refuses to begin while another copy is open, also one that does not record. It asks the locks, and
    /// a copy that let go of its own would not be seen.
    @Test(arguments: [(LiveStop.quit, false), (.uninstallKeepingRecord, true)])
    func `the copy that records sees a second one for as long as that is open`(
        why: LiveStop, isSeen: Bool
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-wiring-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let database = folder.appending(path: "Sight.sqlite")
        let first = try OpenCopy(beside: database)
        #expect(!first.isAnotherOpen)
        let second = LiveWiring(parts: Self.overFiles(at: database))
        await second.start()
        #expect(await second.standing == .secondCopy)
        #expect(first.isAnotherOpen)
        #expect(await second.stop(why) == .ended(isRebuildOwed: nil))
        #expect(first.isAnotherOpen == isSeen, "a quit lets go of it, and a removal only as the process ends")
        #expect(await second.standing == .over)
    }

    /// Scripted parts whose locks and database are real ones.
    private static func overFiles(at database: URL) -> ScriptedParts {
        ScriptedParts(
            locks: { try OpenCopy(beside: database) },
            store: { try await MetricsStore.open(at: database) }
        )
    }

    /// Each file of a folder by its name, with what it holds and when it was last written.
    private static func files(in folder: URL) throws -> [String: FileState] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
        return try Dictionary(uniqueKeysWithValues: paths.map { path in
            let file = folder.appending(path: path)
            let written = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            let name = file.path(percentEncoded: false)
            let bytes = FileManager.default.contents(atPath: name) // may be missing: the test fails then
            return try (path, FileState(bytes: #require(bytes), written: written))
        })
    }

    private struct FileState: Equatable {
        let bytes: Data
        let written: Date?
    }
}
