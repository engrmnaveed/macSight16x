// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// What a clearing leaves that fills up the disk (store.md §15.8). It needs a volume of its own of about 250 MB with
/// nothing on it, which it fills, so it runs only when it is given one:
///
///     SIGHT_SMALL_VOLUME=<where it is mounted> \
///         swift test --package-path Packages/SightStore --filter FlowFullDiskTests
@Suite(.enabled(if: ProcessInfo.processInfo.environment["SIGHT_SMALL_VOLUME"] != nil))
struct FlowFullDiskTests {
    private static let connections = 60000

    /// How much room the volume says is left for the log: far less than the clearing takes.
    private static let room = 20 << 20

    private static func stored(at url: URL) async throws -> SightDatabase {
        let database = try await SightDatabase.open(at: url)
        let store = FlowStore(database: database)
        try await store.scrubFarEnds(of: Made.unrelated)
        let run = try await store.openRun(FlowStoreFixture.looksRun)
        let app = try Made.app("/Applications/Browser.app", process: Made.process(4242))
        for start in stride(from: 0, to: connections, by: 5000) {
            try await store.write(FlowBatch(changes: (start ..< start + 5000).map { number in
                var flow = try MadeFlow.seen(1, at: Double(number), app)
                flow.identifier = Made.id(number)
                let place = UInt64(number * 7919 % connections)
                flow.remote = .known(Endpoint(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: place), port: 443))
                return try flow.opened(run)
            }))
        }
        await database.emptyLog()
        return database
    }

    /// How many bytes a volume says it has free now, with nothing that macOS could free counted.
    private static func free(at folder: URL) throws -> Int {
        let folder = URL(filePath: folder.path(percentEncoded: false))
        return try #require(folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
    }

    /// Fills a volume with a file but for some room.
    private static func fill(_ folder: URL, leaving room: Int) throws -> URL {
        let url = folder.appending(path: "ballast")
        try Data().write(to: url)
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        // Bytes in no order, so that no volume makes them smaller.
        var random = SeededGenerator(state: 1)
        while try free(at: folder) > room + (1 << 20) {
            let words = (0 ..< 1 << 17).map { _ in random.next() }
            try file.write(contentsOf: words.withUnsafeBytes { Data($0) })
            try file.synchronize()
        }
        return url
    }

    /// How large the log of a database is.
    private static func log(of database: SightDatabase) throws -> Int {
        let path = database.url.path(percentEncoded: false) + "-wal"
        return try #require(FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber).intValue
    }

    /// On such a volume that is full, cutting a file is refused as well, so the log keeps the room it took until
    /// something else gives up a little. It takes no more meanwhile.
    @Test(.timeLimit(.minutes(10)))
    func `a clearing that fills the disk changes nothing, and gives its room back once any is free`() async throws {
        let volume = try #require(ProcessInfo.processInfo.environment["SIGHT_SMALL_VOLUME"])
        let folder = URL(filePath: volume).appending(path: "Sight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let browsers = Made.list([Made.appKey("/Applications/Browser.app")])
        let database = try await Self.stored(at: folder.appending(path: "Sight.sqlite"))
        defer { database.close() }
        let other = folder.appending(path: "other")
        try Data(repeating: 1, count: 1 << 20).write(to: other)
        let ballast = try Self.fill(folder, leaving: Self.room)
        let before = try Self.free(at: folder)

        let careful = FlowStore(database: database)
        await #expect(throws: FlowSinkError.writeFailed) { try await careful.scrubFarEnds(of: browsers) }
        guard case let .failed(.noRoom(needed?)) = careful.clearing else {
            Issue.record("it says \(String(describing: careful.clearing))")
            return
        }
        StoreMeasurementTests.report("asked for \(needed) bytes, \(before) free")

        // Nothing says how much room there is, so it is tried. The store would not begin it otherwise.
        let store = FlowStore(database: database, room: DiskRoom { nil })
        var logs: [Int] = []
        for attempt in 1 ... 3 {
            await #expect(throws: FlowSinkError.writeFailed) { try await store.scrubFarEnds(of: browsers) }
            #expect(store.clearing == .failed(.noRoom(needed: nil)))
            try logs.append(Self.log(of: database))
            try StoreMeasurementTests.report("attempt \(attempt): the log has \(logs), \(Self.free(at: folder)) free")
            let (kept, whole) = try await database.pool.read { connection in
                try (
                    Int.fetchOne(connection, sql: "SELECT count(*) FROM flow WHERE destination > 1"),
                    String.fetchAll(connection, sql: "PRAGMA integrity_check")
                )
            }
            #expect(kept == Self.connections && whole == ["ok"])
        }
        #expect(logs.max() == logs.first, "no attempt takes more than the first did")

        try FileManager.default.removeItem(at: other)
        await #expect(throws: FlowSinkError.writeFailed) { try await careful.scrubFarEnds(of: browsers) }
        try StoreMeasurementTests.report("""
        1 MB of something else gone: the log has \(Self.log(of: database)), \(Self.free(at: folder)) free
        """)
        #expect(try Self.log(of: database) == 0, "an attempt that is not begun empties the log too")
        #expect(try Self.free(at: folder) >= before)

        try FileManager.default.removeItem(at: ballast)
        let result = try await store.scrubFarEnds(of: browsers)
        #expect(result.connections == Self.connections)
        #expect(store.clearing == nil)
    }
}
