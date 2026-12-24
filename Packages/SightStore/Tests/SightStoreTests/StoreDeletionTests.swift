// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// What deleting the store's files leaves alone, and what it says where something can't go (store.md §18).
@Suite(.timeLimit(.minutes(25)))
struct StoreDeletionTests {
    /// The places of the record itself, which the store works through where one is a link.
    static let record = ["Sight.sqlite", "Sight.sqlite-wal", "Sight.sqlite-shm", "Sight.sqlite-journal"]

    /// The copy of a check that never finished.
    static let checkCopies = StoreFiles.checkFiles.map { "Sight check copy/" + $0 }

    /// The empty file whose locks say which copies of Sight are open.
    static let lock = "Sight.lock"

    private static func link(_ link: URL, to target: URL) throws {
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    }

    private static func isLink(_ url: URL) throws -> Bool {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return attributes[.type] as? FileAttributeType == .typeSymbolicLink
    }

    // MARK: - Links

    @Test func `a data folder that is a link is seen, and nothing behind it is touched`() async throws {
        let left = try await LeftRecord.make()
        let before = try left.contents()
        let link = left.outer.url.appending(path: "Linked", directoryHint: .notDirectory)
        try Self.link(link, to: left.folder)
        // However the folder is written: with a slash at its end macOS follows the link.
        for folder in [link, left.outer.url.appending(path: "Linked", directoryHint: .isDirectory)] {
            let files = StoreFiles(of: folder.appending(path: "Sight.sqlite"))
            #expect(files.link() == .folder)
            #expect(await files.delete() == .linked(.folder))
        }
        #expect(try left.contents() == before)
        #expect(try Self.isLink(link))
    }

    @Test(arguments: record)
    func `a file of the record that is a link is seen before the first is deleted`(name: String) async throws {
        let left = try await LeftRecord.make()
        let (file, elsewhere) = (left.folder.appending(path: name), left.outer.file("elsewhere"))
        try FileManager.default.moveItem(at: file, to: elsewhere)
        try Self.link(file, to: elsewhere)
        let before = try LeftRecord.contents(of: left.outer.url)
        #expect(left.files.link() == .file)
        #expect(await left.files.delete() == .linked(.file))
        #expect(try LeftRecord.contents(of: left.outer.url) == before)
        #expect(try Self.isLink(file))
    }

    @Test func `a link to nothing is a link too`() async throws {
        let outer = try TemporaryFolder()
        let folder = outer.url.appending(path: "Data", directoryHint: .notDirectory)
        try Self.link(folder, to: outer.file("gone"))
        let files = StoreFiles(of: folder.appending(path: "Sight.sqlite"))
        #expect(files.link() == .folder)
        #expect(await files.delete() == .linked(.folder))
        #expect(try Self.isLink(folder))
    }

    /// A home folder or a Library that somebody moved to another disk. What is deleted is deleted there.
    @Test func `a link further up is followed, since the record itself is what goes`() async throws {
        let left = try await LeftRecord.make()
        let other = try TemporaryFolder()
        try Self.link(other.url.appending(path: "Support", directoryHint: .notDirectory), to: left.outer.url)
        let files = StoreFiles(of: other.file("Support/Data/Sight.sqlite"))
        #expect(files.link() == nil)
        #expect(await files.delete() == .deleted)
        #expect(try LeftRecord.contents(of: left.outer.url).isEmpty)
    }

    /// The store never works through this one, so nothing of Sight's lies behind it.
    @Test func `in the place of the check's folder a link goes as a link`() async throws {
        let left = try await LeftRecord.make()
        let (check, theirs) = (left.folder.appending(path: left.files.checkFolder), left.outer.file("theirs"))
        try FileManager.default.moveItem(at: check, to: theirs)
        try Self.link(check, to: theirs)
        let before = try LeftRecord.contents(of: theirs)
        #expect(left.files.link() == nil)
        #expect(await left.files.delete() == .deleted)
        #expect(try LeftRecord.contents(of: theirs) == before)
        #expect(try LeftRecord.contents(of: left.outer.url).count == before.count + 1, "only theirs is left")
    }

    /// Sight opens no lock through a link, so nothing of its own lies behind this one either.
    @Test(arguments: ["theirs", "nothing"])
    func `in the place of the lock a link goes as a link`(target: String) async throws {
        let left = try await LeftRecord.make()
        let (file, bytes) = (left.folder.appending(path: Self.lock), Data("theirs".utf8))
        try bytes.write(to: left.outer.file("theirs"))
        try FileManager.default.removeItem(at: file)
        try Self.link(file, to: left.outer.file(target))
        #expect(left.files.link() == nil)
        #expect(await left.files.delete() == .deleted)
        #expect(try LeftRecord.contents(of: left.outer.url) == ["theirs": bytes])
    }

    @Test func `the look leaves an open database as it is`() async throws {
        let fixture = try await StoreFixture()
        let url = try await SightDatabaseTests.databaseWithRows(fixture)
        #expect(StoreFiles(of: url).link() == nil)
        fixture.clock.advance(by: 120)
        try await fixture.store.pull(from: fixture.provider)
        #expect(await fixture.store.close())
    }

    // MARK: - What the store did not make

    @Test(arguments: ["a person's.sqlite", "Sight.sqlite.backup", ".DS_Store", "Sight check copy/notes.txt"])
    func `somebody else's file stays, and so does its folder`(name: String) async throws {
        let left = try await LeftRecord.make()
        let bytes = Data("somebody else's".utf8)
        try bytes.write(to: left.folder.appending(path: name))
        #expect(await left.files.delete() == .deletedButNotFolder)
        let after = try left.contents()
        #expect(after[name] == bytes)
        #expect(after.compactMapValues(\.self).count == 1)
    }

    @Test func `somebody else's folder under the name of a file is no file of the record's`() async throws {
        let outer = try TemporaryFolder()
        let folder = outer.file("Data/Sight.sqlite")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: folder.appending(path: "notes.txt"))
        let before = try LeftRecord.contents(of: outer.url)
        #expect(await StoreFiles(of: folder).delete() == .failed)
        #expect(try LeftRecord.contents(of: outer.url) == before)
    }

    // MARK: - What can't go

    @Test func `where the database can't be deleted, nothing is`() async throws {
        let left = try await LeftRecord.make()
        let before = try left.contents()
        let result = try LeftRecord.locking(left.database) { left.files.delete { _ in } }
        #expect(result == .failed)
        #expect(try left.contents() == before)
        let database = try await SightDatabase.open(at: left.database)
        #expect(try await LeftRecord.rows(in: database) == 2)
        #expect(database.close())
    }

    /// The lock stays with it: the copy that uninstalls is still open, and another that is opened must see that.
    @Test(arguments: record.dropFirst() + checkCopies + [lock])
    func `where another file can't be deleted, the rest is, and it says so`(name: String) async throws {
        let left = try await LeftRecord.make()
        let result = try LeftRecord.locking(left.folder.appending(path: name)) { left.files.delete { _ in } }
        #expect(result == .failed)
        #expect(try Set(left.contents().compactMapValues(\.self).keys) == [name, Self.lock])
    }

    @Test func `where the folder can't be changed, nothing is deleted`() async throws {
        let left = try await LeftRecord.make()
        let before = try left.contents()
        let result = try LeftRecord.locking(left.folder) { left.files.delete { _ in } }
        #expect(result == .failed)
        #expect(try left.contents() == before)
    }

    /// It holds no file, so nobody's file is the reason that it stays.
    @Test func `an empty folder that can't be removed is no failure`() async throws {
        let left = try await LeftRecord.make()
        let result = try LeftRecord.locking(left.outer.url) { left.files.delete { _ in } }
        #expect(result == .deleted)
        #expect(try LeftRecord.contents(of: left.outer.url) == ["Data": nil])
    }

    @Test func `a folder that can't be removed for two reasons says whose file is in it`() async throws {
        let left = try await LeftRecord.make()
        try Data("theirs".utf8).write(to: left.folder.appending(path: "notes.txt"))
        let result = try LeftRecord.locking(left.outer.url) { left.files.delete { _ in } }
        #expect(result == .deletedButNotFolder)
        #expect(try Set(left.contents().keys) == ["notes.txt"])
    }

    @Test func `a file in the folder's place is no record, and stays`() async throws {
        let outer = try TemporaryFolder()
        let bytes = Data("theirs".utf8)
        try bytes.write(to: outer.file("Data"))
        let files = StoreFiles(of: outer.file("Data/Sight.sqlite"))
        #expect(files.link() == nil)
        #expect(await files.delete() == .failed)
        #expect(try LeftRecord.contents(of: outer.url) == ["Data": bytes])
    }

    /// Another copy of Sight, opened after the last look for one.
    @Test(arguments: record + checkCopies + [lock])
    func `a file that comes back while the others go is not said to be deleted`(name: String) async throws {
        let left = try await LeftRecord.make()
        let file = left.folder.appending(path: name)
        let result = left.files.delete { gone in
            guard gone == file.lastPathComponent else { return }
            do {
                try Data("new".utf8).write(to: file)
            } catch {
                Issue.record("The file could not be written: \(error)")
            }
        }
        #expect(result == .failed)
        let after = try left.contents().compactMapValues(\.self)
        #expect(after[name] == Data("new".utf8))
        #expect(Set(after.keys) == [name, Self.lock])
    }

    /// It finds no lock by then, so it records, into a database of its own.
    @Test func `a copy that is opened once the lock is gone keeps what it made`() async throws {
        let left = try await LeftRecord.make()
        let made = [Self.lock: Data(), "Sight.sqlite": Data("new".utf8)]
        let result = left.files.delete { gone in
            guard gone == Self.lock else { return }
            do {
                for (name, bytes) in made {
                    try bytes.write(to: left.folder.appending(path: name))
                }
            } catch {
                Issue.record("The files could not be written: \(error)")
            }
        }
        #expect(result == .failed)
        #expect(try left.contents().compactMapValues(\.self) == made)
    }
}
