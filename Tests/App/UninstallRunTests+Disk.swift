// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation
import SightStore
import Synchronization
import Testing

extension UninstallRunTests {
    @Test(arguments: [true, false], [true, false])
    func `the disk away at startup gets its own notice for either answer`(folder: Bool, keep: Bool) async throws {
        let rig = try RecordingRig()
        let outer = rig.folder.appending(path: "support")
        let data = outer.appending(path: "data")
        let file = data.appending(path: "test.sqlite")
        let files = FileManager.default
        if folder {
            try files.createDirectory(at: outer, withIntermediateDirectories: false)
        }
        let link = folder ? data : outer
        try files.createSymbolicLink(at: link, withDestinationURL: rig.folder.appending(path: "away"))
        let owner = rig.make { $0.location = { file } }
        await owner.start()
        #expect(await owner.started.place == nil)
        let example = Example()
        let parts = try await example.make(owner)
        let expected: UninstallEnding = folder
            ? (keep ? .linkedRecordNotOpen(.folder) : .recordIsLinked(.folder)) : .recordOutOfReach
        let model = Uninstaller(parts: parts)
        model.ask()
        while model.state == .idle {
            try Task.checkCancellation()
            await Task.yield()
        }
        model.answer(keep ? .keepData : .deleteData)
        #expect(try await end(model) == expected)
        #expect(model.state == .ended(expected, UninstallNotice(expected)))
        #expect(parts.linkURL?.path == (folder ? data.path : nil))
        #expect(await parts.deleteRecord() == .failed)
        #expect(await example.login.isOn)
        #expect(example.trash.calls.withLock { $0.isEmpty })
        #expect(try files.destinationOfSymbolicLink(atPath: link.path) == rig.folder.appending(path: "away").path)
        _ = await owner.stop(.quit)
    }

    @Test(arguments: [true, false])
    func `a real second copy still bars removal when the folder or its parent goes away`(folder: Bool) async throws {
        let rig = try RecordingRig()
        let outer = rig.folder.appending(path: "support")
        let data = outer.appending(path: "data")
        let file = data.appending(path: "test.sqlite")
        let owner = rig.make {
            $0.location = { file }
            $0.open = { _ in throw StoreError.cannotOpen }
        }
        await owner.start()
        let parts = try await Example().make(owner)
        let link = folder ? data : outer
        let files = FileManager.default
        let moved = rig.folder.appending(path: "moved")
        try files.moveItem(at: link, to: moved)
        try files.createSymbolicLink(at: link, withDestinationURL: moved)
        #expect(!parts.isAnotherCopyOpen())
        let actual = folder ? moved : moved.appending(path: "data")
        let second = try OpenCopy(beside: actual.appending(path: "test.sqlite"))
        defer { withExtendedLifetime(second) {} }
        #expect(!second.mayRecord)
        #expect(parts.isAnotherCopyOpen())
        try files.removeItem(at: link)
        try files.createSymbolicLink(at: link, withDestinationURL: rig.folder.appending(path: "away"))
        let model = Uninstaller(parts: parts)
        model.ask()
        #expect(try await end(model) == .anotherCopyOpen)
        #expect(await parts.deleteRecord() == .failed)
        try files.removeItem(at: link)
        try files.moveItem(at: moved, to: link)
        _ = await owner.stop(.quit)
    }
}
