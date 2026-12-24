// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// Deleting the store's files where the folder that the data folder lies in can't be seen (store.md §18).
@Suite(.timeLimit(.minutes(25)))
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
        #expect(!files.isWithinReach())
        #expect(await files.delete() == .failed)
        try FileManager.default.moveItem(at: other.file("away"), to: left.outer.url)
        #expect(files.isWithinReach(), "with the disk back")
        #expect(try left.contents() == before)
        #expect(await files.delete() == .deleted, "with the disk back")
        #expect(try LeftRecord.contents(of: left.outer.url).isEmpty)
        #expect(files.isWithinReach(), "with nothing left to reach")
    }

    /// The link itself can be seen there, and is what the person is told of.
    @Test func `a data folder that leads to a disk that is away is a link, and within reach`() throws {
        let outer = try TemporaryFolder()
        try FileManager.default.createSymbolicLink(
            at: outer.file("Data"), withDestinationURL: outer.file("away/Data")
        )
        let files = StoreFiles(of: outer.file("Data/Sight.sqlite"))
        #expect(files.link() == .folder)
        #expect(files.isWithinReach())
    }

    @Test func `where there is no folder above, nothing is said to be deleted`() async throws {
        let outer = try TemporaryFolder()
        let files = StoreFiles(of: outer.file("Support/Data/Sight.sqlite"))
        #expect(!files.isWithinReach())
        #expect(await files.delete() == .failed)
        #expect(try LeftRecord.contents(of: outer.url).isEmpty)
    }
}
