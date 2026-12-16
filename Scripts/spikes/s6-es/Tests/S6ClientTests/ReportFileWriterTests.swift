// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import S6Client
@testable import S6Shared
import Testing

/// A folder of one test's own in the user's temporary folder, named by its real path (no link in it, as the writer
/// asks), removed with everything in it when the test ends. Nothing here touches any other folder.
final class WriterScratch {
    let base: String

    init() throws {
        let resolved = try #require(realpath(NSTemporaryDirectory(), nil))
        defer { free(resolved) }
        base = String(cString: resolved) + "/s6-writer-" + UUID().uuidString
        try #require(mkdir(base, 0o700) == 0)
    }

    deinit {
        // A test may have left a folder that its own user cannot write in; give it back before removing it all.
        if let names = FileManager.default.enumerator(atPath: base) {
            for case let name as String in names {
                _ = chmod(base + "/" + name, 0o700)
            }
        }
        try? FileManager.default.removeItem(atPath: base)
    }

    /// The report's folder in this scratch folder.
    var folder: String {
        base + "/report"
    }

    func writer(_ folder: String? = nil, owner: uid_t = getuid()) -> ReportFileWriter {
        ReportFileWriter(folder: Array((folder ?? self.folder).utf8), owner: owner)
    }

    func contents(_ path: String) -> String? {
        FileManager.default.contents(atPath: path).flatMap { String(bytes: $0, encoding: .utf8) }
    }

    func put(_ text: String, at path: String) throws {
        try #require(FileManager.default.createFile(atPath: path, contents: Data(text.utf8)))
    }

    var report: String {
        folder + "/" + ReportFile.name
    }

    var temporary: String {
        folder + "/" + ReportFile.temporaryName
    }

    /// Whether anything, a link included, stands at the path.
    func exists(_ path: String) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0
    }
}

/// The report writer, run as the test's own user on folders the test makes: each refusal is its fixed case, and
/// nothing is written through a link or into anything that was there before.
struct ReportFileWriterTests {
    private static func bytes(_ text: String) -> [UInt8] {
        Array(text.utf8)
    }

    @Test func `the report is written into a folder the writer makes, and replaced whole`() throws {
        let scratch = try WriterScratch()
        #expect(scratch.writer().write(Self.bytes("one\n")) == .written)
        #expect(scratch.contents(scratch.report) == "one\n")
        #expect(!scratch.exists(scratch.temporary))
        var status = stat()
        #expect(lstat(scratch.folder, &status) == 0)
        #expect(ReportFileWriter.isPrivateFolder(status, owner: getuid()))
        #expect(scratch.writer().write(Self.bytes("two\n")) == .written)
        #expect(scratch.contents(scratch.report) == "two\n")
        #expect(!scratch.exists(scratch.temporary))
    }

    @Test func `a build with no folder writes nothing, and a folder whose parent is missing is not made`() throws {
        let scratch = try WriterScratch()
        #expect(ReportFileWriter(folder: nil).write(Self.bytes("x")) == .noFolder)
        #expect(scratch.writer(scratch.base + "/missing/report").write(Self.bytes("x")) == .folderNotMade)
        #expect(!scratch.exists(scratch.base + "/missing"))
    }

    @Test func `a link in place of the folder is refused, and nothing is written where it leads`() throws {
        let scratch = try WriterScratch()
        let elsewhere = scratch.base + "/elsewhere"
        try #require(mkdir(elsewhere, 0o755) == 0)
        try #require(symlink(elsewhere, scratch.folder) == 0)
        #expect(scratch.writer().write(Self.bytes("x")) == .folderNotOpened)
        #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere).isEmpty)
    }

    @Test func `a link anywhere in the folder's path is refused, and no report is written through it`() throws {
        let scratch = try WriterScratch()
        let elsewhere = scratch.base + "/elsewhere"
        try #require(mkdir(elsewhere, 0o755) == 0)
        try #require(symlink(elsewhere, scratch.base + "/through") == 0)
        #expect(scratch.writer(scratch.base + "/through/report").write(Self.bytes("x")) == .folderNotOpened)
        #expect(!scratch.exists(elsewhere + "/report/" + ReportFile.name))
        #expect(!scratch.exists(elsewhere + "/report/" + ReportFile.temporaryName))
    }

    @Test func `a file or a pipe in place of the folder is refused, without waiting`() throws {
        let scratch = try WriterScratch()
        try scratch.put("not a folder", at: scratch.folder)
        #expect(scratch.writer().write(Self.bytes("x")) == .folderNotOpened)
        #expect(scratch.contents(scratch.folder) == "not a folder")
        try #require(unlink(scratch.folder) == 0)
        try #require(mkfifo(scratch.folder, 0o600) == 0)
        #expect(scratch.writer().write(Self.bytes("x")) == .folderNotOpened)
    }

    @Test(arguments: [
        (mode_t(0o755), true), (0o700, true), (0o555, true), (0o775, false), (0o757, false), (0o777, false),
    ])
    func `a folder others may write in is refused`(mode: mode_t, accepted: Bool) throws {
        let scratch = try WriterScratch()
        try #require(mkdir(scratch.folder, 0o700) == 0)
        try #require(chmod(scratch.folder, mode) == 0)
        let outcome = scratch.writer().write(Self.bytes("x"))
        // A folder the test's own user may not write in passes the check and cannot take the temporary file.
        let expected: ReportWriteOutcome = !accepted ? .folderRefused : mode & 0o200 == 0 ? .notOpened : .written
        #expect(outcome == expected)
    }

    @Test func `a folder of another user is refused`() throws {
        let scratch = try WriterScratch()
        #expect(scratch.writer(owner: getuid() &+ 1).write(Self.bytes("x")) == .folderRefused)
        #expect(!scratch.exists(scratch.report))
        #expect(scratch.writer().write(Self.bytes("x")) == .written)
    }

    @Test func `a stale temporary file is removed and made anew, and what a link at its name leads to is untouched`()
        throws
    {
        let scratch = try WriterScratch()
        try #require(mkdir(scratch.folder, 0o755) == 0)
        let kept = scratch.base + "/kept"
        try scratch.put("keep", at: kept)

        try scratch.put("half a report", at: scratch.temporary)
        #expect(scratch.writer().write(Self.bytes("one")) == .written)
        #expect(scratch.contents(scratch.report) == "one")

        try #require(link(kept, scratch.temporary) == 0)
        #expect(scratch.writer().write(Self.bytes("two")) == .written)
        #expect(scratch.contents(scratch.report) == "two")
        #expect(scratch.contents(kept) == "keep")

        try #require(symlink(kept, scratch.temporary) == 0)
        #expect(scratch.writer().write(Self.bytes("three")) == .written)
        #expect(scratch.contents(scratch.report) == "three")
        #expect(scratch.contents(kept) == "keep")

        try #require(mkfifo(scratch.temporary, 0o600) == 0)
        #expect(scratch.writer().write(Self.bytes("four")) == .written)
        #expect(scratch.contents(scratch.report) == "four")
        #expect(!scratch.exists(scratch.temporary))
    }

    @Test func `a folder at the temporary name is not removed, and a folder at the report's name is not replaced`()
        throws
    {
        let scratch = try WriterScratch()
        try #require(mkdir(scratch.folder, 0o755) == 0)
        try #require(mkdir(scratch.temporary, 0o755) == 0)
        #expect(scratch.writer().write(Self.bytes("x")) == .staleNotRemoved)
        #expect(!scratch.exists(scratch.report))
        try #require(rmdir(scratch.temporary) == 0)
        try #require(mkdir(scratch.report, 0o755) == 0)
        #expect(scratch.writer().write(Self.bytes("x")) == .notRenamed)
        var status = stat()
        #expect(lstat(scratch.report, &status) == 0 && status.st_mode & S_IFMT == S_IFDIR)
    }

    @Test func `a report replaces a link at the report's name, not what it leads to`() throws {
        let scratch = try WriterScratch()
        try #require(mkdir(scratch.folder, 0o755) == 0)
        let kept = scratch.base + "/kept"
        try scratch.put("keep", at: kept)
        try #require(symlink(kept, scratch.report) == 0)
        #expect(scratch.writer().write(Self.bytes("new")) == .written)
        #expect(scratch.contents(kept) == "keep")
        var status = stat()
        #expect(lstat(scratch.report, &status) == 0 && status.st_mode & S_IFMT == S_IFREG)
        #expect(scratch.contents(scratch.report) == "new")
    }
}
