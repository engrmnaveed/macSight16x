// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// Deleting the store's files where the folder that the data folder lies in can't be seen (store.md §17).
@Suite(.timeLimit(.minutes(10)))
struct StoreOuterFolderTests {
    /// Application Support or a whole Library that somebody moved to a disk which is not connected now. Every file is
    /// on that disk still.
    @Test func `where the folder above leads to a disk that is away, nothing is said to be deleted`() async throws {
        let left = try await LeftRecord.make()
        let other = try TemporaryFolder()
        try FileManager.default.createSymbolicLink(at: other.file("Support"), withDestinationURL: left.outer.url)
        let files = StoreFiles(of: other.file("Support/Data/Sight.sqlite"))
        let before = try left.contents()

        try FileManager.default.moveItem(at: left.outer.url, to: other.file("away"))
        #expect(files.link() == nil)
        #expect(await files.delete() == .failed)
        try FileManager.default.moveItem(at: other.file("away"), to: left.outer.url)
        #expect(try left.contents() == before)
        #expect(await files.delete() == .deleted, "with the disk back")
        #expect(try LeftRecord.contents(of: left.outer.url).isEmpty)
    }

    @Test func `where there is no folder above, nothing is said to be deleted`() async throws {
        let outer = try TemporaryFolder()
        #expect(await StoreFiles(of: outer.file("Support/Data/Sight.sqlite")).delete() == .failed)
        #expect(try LeftRecord.contents(of: outer.url).isEmpty)
    }
}
