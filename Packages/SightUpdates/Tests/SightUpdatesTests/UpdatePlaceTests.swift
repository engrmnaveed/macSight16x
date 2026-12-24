// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUpdates
import Testing

/// Which apps this account can replace without an administrator.
struct UpdatePlaceTests {
    /// Makes an app in a folder of its own, which is gone afterwards.
    private func withApp(_ body: (_ app: URL, _ folder: URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-tests.place.\(UUID().uuidString)")
        let app = folder.appending(path: "Made Up.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(app, folder)
    }

    private func set(_ mode: Int, of place: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: mode], ofItemAtPath: place.path(percentEncoded: false)
        )
    }

    @Test func `an app of this account in a folder it can write to can be replaced`() throws {
        try withApp { app, _ in
            #expect(UpdatePlace.mayReplace(app))
        }
    }

    @Test func `one that can't be written to, or whose folder can't be, is not replaced`() throws {
        try withApp { app, folder in
            for place in [app, folder] {
                try set(0o555, of: place)
                #expect(!UpdatePlace.mayReplace(app))
                try set(0o755, of: place)
            }
            #expect(UpdatePlace.mayReplace(app))
        }
    }

    @Test func `an app of somebody else, and one that is not there, is not replaced`() {
        #expect(!UpdatePlace.mayReplace(URL(filePath: "/System/Applications/Calculator.app")))
        #expect(!UpdatePlace.mayReplace(FileManager.default.temporaryDirectory.appending(path: "nothing.app")))
    }

    /// An app that an administrator put in place belongs to root, and a new one could not.
    @Test func `another owner can't be given, and this account's own can`() {
        #expect(!UpdatePlace.canGive(owner: 0, group: 0))
        #expect(UpdatePlace.canGive(owner: getuid(), group: getgid()))
    }
}
