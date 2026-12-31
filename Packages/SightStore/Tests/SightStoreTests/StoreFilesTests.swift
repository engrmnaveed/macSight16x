// SPDX-License-Identifier: Apache-2.0

import Foundation
import GRDB
import SightCore
@testable import SightStore
import SightVitals
import Synchronization
import Testing

/// The list of the store's files, and deleting them (store.md §18). Links and failures are in `StoreDeletionTests`.
@Suite(.timeLimit(.minutes(25)))
struct StoreFilesTests {
    // MARK: - The list

    /// **A name may be added here, and none is ever taken off:** a later version must still delete what an earlier one
    /// left.
    @Test func `the list has every name that any version made`() {
        let files = StoreFiles(of: URL(filePath: "/nowhere/Sight.sqlite"))
        #expect(files.record == ["Sight.sqlite", "Sight.sqlite-wal", "Sight.sqlite-shm", "Sight.sqlite-journal"])
        #expect(files.lock == "Sight.lock")
        #expect(files.checkFolder == "Sight check copy")
        #expect(StoreFiles.checkFiles == [
            "copy for checking.sqlite",
            "copy for checking.sqlite-wal",
            "copy for checking.sqlite-shm",
            "copy for checking.sqlite-journal",
        ])
    }

    /// The folder is looked at as each statement of the writer begins, while the files are checked and rebuilt, and
    /// after each thing that a store does.
    @Test func `whatever the store does, it makes no file that is not on the list`() async throws {
        let fixture = try await StoreFixture()
        let folder = fixture.folder.url
        let seen = Mutex<Set<String>>([])
        let look: @Sendable () -> Void = {
            do {
                let names = try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
                seen.withLock { $0.formUnion(names) }
            } catch {
                Issue.record("The folder could not be read: \(error)")
            }
        }
        #expect(try OpenCopy(beside: fixture.databaseURL).mayRecord)
        try await use(fixture.store, fixture, look)
        #expect(await fixture.store.close())
        look()
        // Its log is still there, so the copy has one.
        let again = try await SightDatabase.open(at: fixture.databaseURL, rebuild: SightDatabase.rebuild) { look() }
        look()
        #expect(again.close())

        let files = StoreFiles(of: fixture.databaseURL)
        let check = StoreFiles.checkFiles.map { files.checkFolder + "/" + $0 }
        let list = Set(files.record + [files.checkFolder, files.lock] + check)
        let found = seen.withLock(\.self)
        #expect(found.subtracting(list).isEmpty)
        // SQLite writes a journal only until a new file has its log, which no statement of ours falls in.
        #expect(list.subtracting(found).allSatisfy { $0.hasSuffix("-journal") }, "\(list.subtracting(found))")
    }

    /// Fills the three stores, deletes everything in them and rebuilds the files.
    private func use(
        _ store: MetricsStore, _ fixture: StoreFixture, _ look: @escaping @Sendable () -> Void
    ) async throws {
        try await store.database.pool.writeWithoutTransaction { connection in
            connection.trace { _ in look() }
        }
        let provider = GeneratedProvider(clock: fixture.clock, metrics: GeneratedProvider.metrics(10))
        try await fixture.simulate(provider, for: 7200)
        let flows = FlowStore(database: store.database, rebuild: { connection in
            look()
            try SightDatabase.rebuild(connection)
            look()
        })
        try await flows.scrubFarEnds(of: Made.unrelated)
        _ = try await flows.openRun(FlowStoreFixture.looksRun)
        let answers = try #require(ProgramAnswerStore(database: store.database, build: "1", clock: fixture.clock))
        try await answers.keep(.agent, for: AnswerFixture.program())
        look()
        #expect(try await flows.eraseActivity(at: StoreFixture.at(7200)) == .done)
        #expect(try await answers.eraseAll() == .done)
        #expect(try await store.eraseAll() == .erased)
        look()
    }

    // MARK: - Deleting

    @Test func `every file goes, the database first and the lock last, and then the folder`() async throws {
        let left = try await LeftRecord.make()
        #expect(try LeftRecord.holders(in: left.folder).count == 6, "the shared memory holds no text")
        #expect(left.files.link() == nil)
        #expect(await left.files.delete() == .deleted)
        #expect(try LeftRecord.contents(of: left.outer.url).isEmpty)
    }

    /// The copy that uninstalls has the locks until it ends, and the file goes last. So a copy that is opened while the
    /// rest goes may not record, and makes no database.
    @Test func `a copy that is opened during a deletion may not record, and the next one after it may`() async throws {
        let left = try await LeftRecord.make()
        let uninstalling = try OpenCopy(beside: left.database)
        #expect(uninstalling.mayRecord)
        var mayRecord: [Bool] = []
        let result = left.files.delete { gone in
            guard gone != left.files.lock else { return }
            do {
                try mayRecord.append(OpenCopy(beside: left.database).mayRecord)
            } catch {
                Issue.record("A copy could not say that it is open: \(error)")
            }
        }
        #expect(result == .deleted)
        #expect(mayRecord == Array(repeating: false, count: left.files.record.count + StoreFiles.checkFiles.count))
        #expect(try LeftRecord.contents(of: left.outer.url).isEmpty)
        #expect(try OpenCopy(beside: left.database).mayRecord)
        #expect(uninstalling.mayRecord)
    }

    /// Dying is the folder as it was after a step, opened as the next start opens it.
    @Test func `wherever it is cut off, a start finds the whole record or a new one with no old text`() async throws {
        let left = try await LeftRecord.make()
        let cuts = try TemporaryFolder()
        var gone: [String] = []
        func cut() {
            do {
                try FileManager.default.copyItem(at: left.folder, to: cuts.file("\(gone.count)"))
            } catch {
                Issue.record("The folder could not be copied: \(error)")
            }
        }
        cut()
        let result = left.files.delete { name in
            gone.append(name)
            cut()
        }
        #expect(result == .deleted)
        #expect(gone == left.files.record + StoreFiles.checkFiles + ["Sight.lock"])

        for steps in 0 ... gone.count {
            let folder = cuts.file("\(steps)")
            let database = try await SightDatabase.open(at: folder.appending(path: "Sight.sqlite"))
            #expect(try await LeftRecord.rows(in: database) == (steps == 0 ? 2 : 0), "after \(steps) steps")
            if steps > 0 {
                #expect(try LeftRecord.holders(in: folder).isEmpty, "after \(steps) steps")
            }
            try await database.pool.write { connection in
                try connection
                    .execute(sql: "INSERT INTO metric_series (source, name, instance_kind) VALUES ('cpu', 'new', 0)")
            }
            #expect(database.close(), "after \(steps) steps")
        }
    }

    @Test func `where nothing was recorded there is nothing to delete`() async throws {
        let outer = try TemporaryFolder()
        let files = StoreFiles(of: outer.file("Data/Sight.sqlite"))
        #expect(files.link() == nil)
        #expect(await files.delete() == .deleted)
        #expect(try LeftRecord.contents(of: outer.url).isEmpty)
    }

    @Test func `a record that does not open is deleted too`() async throws {
        let outer = try TemporaryFolder()
        let database = outer.file("Data/Sight.sqlite")
        try FileManager.default.createDirectory(at: outer.file("Data"), withIntermediateDirectories: false)
        try Data("No database at all.".utf8).write(to: database)
        await #expect(throws: StoreError.failedIntegrityCheck) { try await SightDatabase.open(at: database) }
        #expect(await StoreFiles(of: database).delete() == .deleted)
        #expect(try LeftRecord.contents(of: outer.url).isEmpty)
    }

    @Test func `a caller that is cancelled does not cut it off`() async throws {
        let left = try await LeftRecord.make()
        let files = left.files
        let deleting = Task {
            while !Task.isCancelled {
                await Task.yield()
            }
            return await files.delete()
        }
        deleting.cancel()
        #expect(await deleting.value == .deleted)
        #expect(try LeftRecord.contents(of: left.outer.url).isEmpty)
    }

    // MARK: - Who may delete

    /// Every other file of the store's leaves the disk's files alone, so what can go is what stands on the list.
    @Test func `nothing else in the store deletes a file`() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Sources/SightStore")
        let sources = try FileManager.default.subpathsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { $0.hasSuffix(".swift") }
        #expect(sources.count > 50)
        // With no word boundary: Swift sees none after the point in "manager.removeItem".
        let deleting = /removeItem|trashItem|replaceItem|unlink|rmdir|removefile/
        let found = try sources.reduce(into: [String: Int]()) { found, source in
            let text = try String(contentsOf: folder.appending(path: source), encoding: .utf8)
            found[source] = text.matches(of: deleting).count
        }
        // The database's own two are the check's: a copy that is left from before, and the one that it made.
        #expect(found.filter { $0.value > 0 } == ["HeldFolder.swift": 2, "SightDatabase.swift": 2])
    }
}
