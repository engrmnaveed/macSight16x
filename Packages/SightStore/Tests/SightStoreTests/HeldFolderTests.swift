// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// Looking and deleting by name in a folder that is held open, without following a link.
struct HeldFolderTests {
    /// A folder with a file, a folder with a file in it, a link to each, and one that leads nowhere.
    private static func world() throws -> TemporaryFolder {
        let world = try TemporaryFolder()
        try FileManager.default.createDirectory(at: world.file("folder"), withIntermediateDirectories: false)
        for file in ["file", "folder/inner"] {
            try Data(file.utf8).write(to: world.file(file))
        }
        for target in ["file", "folder", "nothing"] {
            try FileManager.default.createSymbolicLink(
                at: world.file("link to \(target)"), withDestinationURL: world.file(target)
            )
        }
        return world
    }

    /// The path of something in the folder, or of the folder itself, with no slash at its end.
    private static func path(_ name: String? = nil, in world: TemporaryFolder) -> String {
        let folder = world.url.path(percentEncoded: false)
        return (folder.hasSuffix("/") ? String(folder.dropLast()) : folder) + (name.map { "/" + $0 } ?? "")
    }

    /// The folder itself, held open.
    private static func hold(_ world: TemporaryFolder) throws -> HeldFolder {
        guard let held = HeldFolder(followingLinksTo: path(in: world)) else { throw CocoaError(.fileReadUnknown) }
        return held
    }

    @Test func `it is opened through a link by its path, and never by its name in another`() throws {
        let world = try Self.world()
        let outer = try Self.hold(world)
        for (name, opens, opensInside) in [
            ("folder", true, true), ("link to folder", true, false), ("file", false, false),
            ("link to file", false, false), ("link to nothing", false, false), ("nothing", false, false),
        ] {
            let isOpen = HeldFolder(followingLinksTo: Self.path(name, in: world)) != nil
            let isOpenInside = HeldFolder(name, in: outer) != nil
            #expect(isOpen == opens, "\(name)")
            #expect(isOpenInside == opensInside, "\(name)")
        }
    }

    @Test func `it says what lies under a name, and of a link that it is one`() throws {
        let world = try Self.world()
        let held = try Self.hold(world)
        for (name, entry) in [
            ("file", HeldFolder.Entry.other), ("folder", .folder), ("nothing", .nothing), ("link to file", .link),
            ("link to folder", .link), ("link to nothing", .link),
        ] {
            let inside = held.entry(name)
            #expect(inside == entry, "\(name)")
            #expect(HeldFolder.entry(atPath: Self.path(name, in: world)) == entry, "\(name)")
        }
        #expect(HeldFolder.entry(atPath: Self.path("file/inner", in: world)) == .unknown)
    }

    /// Twice each, since reading a folder goes on where the last reading ended.
    @Test(arguments: ["file", ".DS_Store", ".f", "..file", "link to nothing", "folder"])
    func `it is empty only where nothing lies in it`(name: String) throws {
        let (world, empty) = try (Self.world(), TemporaryFolder())
        let held = try Self.hold(empty)
        let atFirst = [held.isSeenToBeEmpty(), held.isSeenToBeEmpty()]
        #expect(atFirst == [true, true])
        for hidden in [".DS_Store", ".f", "..file"] {
            try Data().write(to: world.file(hidden))
        }
        try FileManager.default.moveItem(at: world.file(name), to: empty.file(name))
        let after = [held.isSeenToBeEmpty(), held.isSeenToBeEmpty()]
        #expect(after == [false, false])
    }

    @Test func `it deletes a link and not what the link leads to`() throws {
        let world = try Self.world()
        let held = try Self.hold(world)
        for name in ["link to file", "link to folder", "link to nothing", "nothing"] {
            let error = held.deleteFile(name)
            #expect(error == nil, "\(name)")
        }
        let (folderAsFile, fullFolder) = (held.deleteFile("folder"), held.deleteEmptyFolder("folder"))
        #expect(folderAsFile != nil)
        #expect(fullFolder == ENOTEMPTY)
        #expect(try LeftRecord.contents(of: world.url) == [
            "file": Data("file".utf8), "folder": nil, "folder/inner": Data("folder/inner".utf8),
        ])
    }
}
