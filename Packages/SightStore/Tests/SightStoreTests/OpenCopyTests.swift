// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightStore
import Testing

/// Which of the copies of Sight that are open over one database may record (store.md §17). Each value here stands for
/// a copy: the locks belong to the opened file, so two in one process stand in each other's way as two processes do.
struct OpenCopyTests {
    private let folder: TemporaryFolder
    private let database: URL

    init() throws {
        folder = try TemporaryFolder()
        database = folder.file("Data/Sight.sqlite")
    }

    @Test func `a copy that is alone may record, and sees no other`() throws {
        let copy = try OpenCopy(beside: database)
        #expect(copy.mayRecord)
        #expect(!copy.isAnotherOpen)
        #expect(!copy.isAnotherOpen, "asking takes nothing")
    }

    @Test func `of two copies the first records, and each sees the other`() throws {
        let first = try OpenCopy(beside: database)
        let second = try OpenCopy(beside: database)
        #expect(first.mayRecord)
        #expect(!second.mayRecord)
        #expect(first.isAnotherOpen)
        #expect(second.isAnotherOpen)
    }

    /// Asking is no taking: a copy that comes while another asks is not refused for it.
    @Test func `a copy that asked for others is in nobody's way`() throws {
        let first = try OpenCopy(beside: database)
        #expect(!first.isAnotherOpen)
        let second = try OpenCopy(beside: database)
        #expect(second.isAnotherOpen)
        #expect(first.isAnotherOpen)
    }

    @Test func `when the first copy ends, the next one to start may record`() throws {
        var first: OpenCopy? = try OpenCopy(beside: database)
        let second = try OpenCopy(beside: database)
        #expect(first?.mayRecord == true)
        first = nil
        #expect(!second.isAnotherOpen)
        #expect(!second.mayRecord, "one that is open stays what it is")
        let third = try OpenCopy(beside: database)
        #expect(third.mayRecord)
        #expect(second.isAnotherOpen)
    }

    @Test func `the first copy sees when the second ends`() throws {
        let first = try OpenCopy(beside: database)
        var second: OpenCopy? = try OpenCopy(beside: database)
        #expect(first.isAnotherOpen)
        #expect(second?.mayRecord == false)
        second = nil
        #expect(!first.isAnotherOpen)
    }

    @Test func `of many that start at once, one records`() async throws {
        let copies = try await withThrowingTaskGroup(of: OpenCopy.self) { group in
            for _ in 0 ..< 40 {
                group.addTask { [database] in try OpenCopy(beside: database) }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(copies.count { $0.mayRecord } == 1)
        let seeAnother = copies.count { $0.isAnotherOpen }
        #expect(seeAnother == 40)
    }

    @Test func `copies over other databases have nothing to do with each other`() throws {
        let one = try OpenCopy(beside: database)
        let other = try OpenCopy(beside: folder.file("Other/Sight.sqlite"))
        #expect(one.mayRecord)
        #expect(other.mayRecord)
        #expect(!one.isAnotherOpen)
        #expect(!other.isAnotherOpen)
    }

    /// The store opens its file beside it, and neither is in the other's way.
    @Test func `the database is opened beside it`() async throws {
        let copy = try OpenCopy(beside: database)
        let opened = try await SightDatabase.open(at: database)
        #expect(copy.mayRecord)
        #expect(!copy.isAnotherOpen)
        opened.close()
        #expect(try !OpenCopy(beside: database).mayRecord)
    }

    // MARK: - The file

    @Test func `the file is empty and its owner's only, as its folder is`() throws {
        _ = try OpenCopy(beside: database)
        let file = OpenCopy.file(beside: database)
        #expect(file.lastPathComponent == "Sight.lock")
        let attributes = try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))
        #expect(attributes[.size] as? Int == 0)
        #expect(attributes[.posixPermissions] as? Int == 0o600)
        let folder = try FileManager.default.attributesOfItem(
            atPath: file.deletingLastPathComponent().path(percentEncoded: false)
        )
        #expect(folder[.posixPermissions] as? Int == 0o700)
    }

    /// A program that Sight starts would keep the locks after Sight has quit.
    @Test func `a program that a copy starts does not get the file`() throws {
        let copy = try OpenCopy(beside: database)
        #expect(fcntl(copy.descriptor, F_GETFD) & FD_CLOEXEC != 0)
    }

    @Test func `a link in the file's place is not followed`() throws {
        let file = OpenCopy.file(beside: database)
        let elsewhere = folder.file("elsewhere")
        try Data().write(to: elsewhere)
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: elsewhere)
        #expect(throws: StoreError.cannotOpen) { try OpenCopy(beside: database) }
    }

    @Test func `where the folder cannot be made it throws`() throws {
        try Data().write(to: folder.file("Data"))
        #expect(throws: StoreError.cannotOpen) { try OpenCopy(beside: database) }
    }

    // MARK: - A file that is deleted

    /// An uninstall deletes the file and ends. The locks of a file that has no name any more say nothing to the next
    /// copy, which would make a new file and record as well.
    @Test func `a copy that opened the file just before it was deleted takes the new one`() throws {
        let file = OpenCopy.file(beside: database)
        var first: OpenCopy? = try OpenCopy(beside: database)
        #expect(first?.mayRecord == true)
        var openings = 0
        let second = try OpenCopy(beside: database) {
            openings += 1
            guard openings == 1 else { return }
            try? FileManager.default.removeItem(at: file)
            first = nil
        }
        #expect(openings == 2)
        #expect(second.mayRecord)
        let third = try OpenCopy(beside: database)
        #expect(!third.mayRecord)
        #expect(second.isAnotherOpen)
        #expect(third.isAnotherOpen)
    }

    @Test func `where another copy made the new file first, that one records`() throws {
        let file = OpenCopy.file(beside: database)
        var other: OpenCopy?
        let copy = try OpenCopy(beside: database) { [database] in
            guard other == nil else { return }
            try? FileManager.default.removeItem(at: file)
            other = try? OpenCopy(beside: database)
        }
        #expect(other?.mayRecord == true)
        #expect(!copy.mayRecord)
        #expect(copy.isAnotherOpen)
    }

    /// It is then not known whether another copy records.
    @Test func `where the file is deleted every time it throws`() throws {
        let file = OpenCopy.file(beside: database)
        var openings = 0
        #expect(throws: StoreError.cannotOpen) {
            try OpenCopy(beside: database) {
                openings += 1
                try? FileManager.default.removeItem(at: file)
            }
        }
        #expect(openings == OpenCopy.tries)
    }

    // MARK: - A lock that fails

    /// Makes a pipe with a name. It opens as a file does, and the system locks no part of it.
    private func makePipe(at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(mkfifo(url.path(percentEncoded: false), 0o600) == 0)
    }

    /// A lock that failed is not one that this copy has, and not one that another has either.
    @Test func `where the file takes no locks it throws`() throws {
        try makePipe(at: OpenCopy.file(beside: database))
        #expect(throws: StoreError.cannotOpen) { try OpenCopy(beside: database) }
    }

    /// An uninstall asks this before it deletes anything, so what is not known must not read as "nobody".
    @Test func `where asking fails, another copy is taken to be open`() throws {
        let copy = try OpenCopy(beside: database)
        #expect(!copy.isAnotherOpen)
        let url = folder.file("pipe")
        try makePipe(at: url)
        let pipe = open(url.path(percentEncoded: false), O_RDWR | O_CLOEXEC)
        try #require(pipe >= 0)
        defer { close(pipe) }
        // From here on the copy's own descriptor is the pipe's, and every question about locks fails.
        try #require(dup2(pipe, copy.descriptor) == copy.descriptor)
        #expect(copy.isAnotherOpen)
    }
}
