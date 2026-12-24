// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// Asking the disk to write a deletion out before it is said (store.md §18). What a disk then does no test can see.
/// These hold only that it is asked, for which folder and when, and that its answer changes nothing.
@Suite(.timeLimit(.minutes(25)))
struct StoreWriteOutTests {
    /// A record with somebody else's files, and the folders that are asked for, each by those of the files in it.
    struct Asked {
        let theirs: [String]
        let folders: [[String]]
        let result: StoreDeletion
    }

    private static let neighbor = "neighbor.txt"

    @Test(arguments: [
        // The data folder, with nothing left in it, and the one that it lay in.
        Asked(theirs: [], folders: [[], [neighbor]], result: .deleted),
        Asked(theirs: ["notes.txt"], folders: [["notes.txt"]], result: .deletedButNotFolder),
        // The check's folder, and the data folder.
        Asked(theirs: ["Sight check copy/draft.txt"], folders: [["draft.txt"], []], result: .deletedButNotFolder),
    ], [true, false])
    func `the disk is asked for each folder in which files went, once they are gone`(
        asked: Asked, isTaken: Bool
    ) async throws {
        let left = try await LeftRecord.make()
        try Data().write(to: left.outer.file(Self.neighbor))
        for name in asked.theirs {
            try Data().write(to: left.folder.appending(path: name))
        }
        let theirs = [Self.neighbor, "notes.txt", "draft.txt"]
        let names = left.files.record + StoreFiles.checkFiles + [left.files.lock] + theirs
        var folders: [[String]] = []
        let result = left.files.delete { _ in } writingOut: { folder in
            var found: [String] = []
            for name in names where folder.entry(name) != .nothing {
                found.append(name)
            }
            folders.append(found)
            return isTaken
        }
        #expect(folders == asked.folders)
        #expect(result == asked.result)
    }

    @Test(arguments: ["Sight.sqlite", "Sight.sqlite-wal", "Sight.lock"])
    func `where something can't be deleted, the disk is not waited for`(name: String) async throws {
        let left = try await LeftRecord.make()
        var count = 0
        let result = try LeftRecord.locking(left.folder.appending(path: name)) {
            left.files.delete { _ in } writingOut: { _ in
                count += 1
                return true
            }
        }
        #expect(result == .failed)
        #expect(count == 0)
    }

    /// On the disk that the tests run on. It says nothing of any other.
    @Test func `the system takes the request for a folder`() throws {
        let folder = try TemporaryFolder()
        guard let held = HeldFolder(followingLinksTo: folder.url.path(percentEncoded: false)) else {
            throw CocoaError(.fileReadUnknown)
        }
        let isTaken = held.writeOut()
        #expect(isTaken)
    }
}
