// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// Deleting the store's files while somebody moves the data folder, or the one that it lies in (store.md §17).
@Suite(.timeLimit(.minutes(10)))
struct StoreSwappedFolderTests {
    private static let bytes = Data("theirs".utf8)

    /// What stands in the folder's place when the last of the data has gone.
    struct Swap {
        /// A file in the folder that stands there by then, or `nil` for no folder.
        let file: String?
        let result: StoreDeletion
    }

    @Test(arguments: [
        Swap(file: "Sight.sqlite", result: .failed), Swap(file: "Sight.lock", result: .failed),
        Swap(file: "Sight check copy/copy for checking.sqlite", result: .failed),
        Swap(file: "notes.txt", result: .deletedButNotFolder), Swap(file: nil, result: .deleted),
    ])
    func `where the folder is moved away meanwhile, what stands in its place is looked at`(swap: Swap) async throws {
        let left = try await LeftRecord.make()
        let elsewhere = left.outer.file("elsewhere")
        let last = try #require(StoreFiles.checkFiles.last)
        let result = left.files.delete { name in
            guard name == last else { return }
            do {
                try FileManager.default.moveItem(at: left.folder, to: elsewhere)
                guard let file = swap.file else { return }
                let theirs = left.folder.appending(path: file)
                try FileManager.default.createDirectory(
                    at: theirs.deletingLastPathComponent(), withIntermediateDirectories: true
                )
                try Self.bytes.write(to: theirs)
            } catch {
                Issue.record("The folder could not be swapped: \(error)")
            }
        }
        #expect(result == swap.result)
        #expect(try LeftRecord.contents(of: elsewhere).isEmpty, "the files went with the folder that held them")
        let after = try LeftRecord.contents(of: left.outer.url).compactMapValues(\.self)
        #expect(after == (swap.file.map { ["Data/" + $0: Self.bytes] } ?? [:]))
    }

    /// The path is not walked again: the folder goes where it was found, and one that has its path by then stays.
    @Test func `where the folder above is moved away meanwhile, the data folder goes with it`() async throws {
        let left = try await LeftRecord.make()
        let other = try TemporaryFolder()
        let result = left.files.delete { name in
            guard name == "Sight.sqlite" else { return }
            do {
                try FileManager.default.moveItem(at: left.outer.url, to: other.file("moved"))
                try FileManager.default.createDirectory(at: left.folder, withIntermediateDirectories: true)
            } catch {
                Issue.record("The folder could not be moved: \(error)")
            }
        }
        #expect(result == .deleted)
        #expect(try LeftRecord.contents(of: other.url) == ["moved": nil])
        #expect(try LeftRecord.contents(of: left.outer.url) == ["Data": nil])
    }
}
