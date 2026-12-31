// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import Synchronization
import Testing

/// Neither the bundle nor the Trash is a real one. Even a second bundle of the same version is a different copy.
struct UninstallBundleTests {
    private final class Trash: UninstallTrash, Sendable {
        let readOnly: Bool
        let permitted: Bool
        let available: Bool
        let accepts: Bool
        let onCheck: @Sendable () -> Void
        let calls = Mutex<[URL]>([])

        init(
            readOnly: Bool = false, permitted: Bool = true, available: Bool = true, accepts: Bool = true,
            onCheck: @escaping @Sendable () -> Void = {}
        ) {
            self.readOnly = readOnly
            self.permitted = permitted
            self.available = available
            self.accepts = accepts
            self.onCheck = onCheck
        }

        func isReadOnly(_: URL) -> Bool {
            readOnly
        }

        func mayRemove(_: URL) -> Bool {
            permitted
        }

        func hasTrash(_: URL) -> Bool {
            onCheck()
            return available
        }

        func move(_ url: URL) throws {
            calls.withLock { $0.append(url) }
            guard accepts else { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("moved"))
        }
    }

    private let files = FileManager.default
    private let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    private var home: URL {
        root.appending(path: "home")
    }

    private var bundle: URL {
        home.appending(path: "build/Copy.app")
    }

    private func make(_ url: URL, id: String = SightProduct.appBundleIdentifier) throws {
        let contents = url.appending(path: "Contents")
        try files.createDirectory(at: contents, withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": id], format: .xml, options: 0
        )
        try data.write(to: contents.appending(path: "Info.plist"))
    }

    @Test(arguments: UninstallApp.allCases)
    func `the look has five answers and never moves anything`(answer: UninstallApp) async throws {
        defer { try? files.removeItem(at: root) }
        let shared = root.appending(path: "home-other/Copy.app")
        let url = answer == .movesForEveryAccount || answer == .staysForThisAccount ? shared : bundle
        try make(url)
        let trash = switch answer {
        case .moves, .movesForEveryAccount: Trash()
        case .staysForThisAccount: Trash(permitted: false)
        case .staysReadOnly: Trash(readOnly: true, permitted: false)
        case .staysWithoutTrash: Trash(available: false)
        }
        let part = UninstallBundle(url: url, home: home, trash: trash)
        #expect(await part.app() == answer)
        if !answer.canMove {
            #expect(await !part.moveAppToTrash())
        }
        #expect(trash.calls.withLock { $0 }.isEmpty)
        #expect(files.fileExists(atPath: url.path))
    }

    @Test func `a link from home to a shared build warns every account and remembers the real place`() async throws {
        defer { try? files.removeItem(at: root) }
        let shared = root.appending(path: "shared/Copy.app")
        try make(shared)
        try files.createDirectory(at: home, withIntermediateDirectories: true)
        let link = bundle.deletingLastPathComponent()
        try files.createSymbolicLink(at: link, withDestinationURL: shared.deletingLastPathComponent())
        let trash = Trash()
        let part = UninstallBundle(url: bundle, home: home, trash: trash)
        #expect(await part.app() == .movesForEveryAccount)
        try files.removeItem(at: link)
        try make(bundle)
        #expect(await part.moveAppToTrash())
        #expect(trash.calls.withLock { $0.map(\.path) } == [shared.path])
        #expect(files.fileExists(atPath: bundle.path))
        #expect(!files.fileExists(atPath: shared.path))
    }

    @Test func `a link in the bundle's own place at launch is refused`() async throws {
        defer { try? files.removeItem(at: root) }
        try make(bundle)
        let link = home.appending(path: "Link.app")
        try files.createSymbolicLink(at: link, withDestinationURL: bundle)
        let trash = Trash()
        let part = UninstallBundle(url: link, home: home, trash: trash)
        #expect(await part.app() == .staysForThisAccount)
        #expect(await !part.moveAppToTrash())
        #expect(trash.calls.withLock { $0 }.isEmpty)
        #expect(files.fileExists(atPath: bundle.path))
    }

    @Test(arguments: [true, false])
    func `the Trash gets just the running copy and a refusal leaves it intact`(accepts: Bool) async throws {
        defer { try? files.removeItem(at: root) }
        let other = home.appending(path: "Copy.app")
        try make(bundle)
        try make(other)
        let trash = Trash(accepts: accepts)
        let part = UninstallBundle(url: bundle, home: home, trash: trash)
        #expect(await part.moveAppToTrash() == accepts)
        #expect(trash.calls.withLock { $0 } == [bundle])
        #expect(files.fileExists(atPath: bundle.path) == !accepts)
        #expect(files.fileExists(atPath: other.path))
        #expect(files.fileExists(atPath: bundle.appendingPathExtension("moved").path) == accepts)
    }

    @Test func `the last look follows even the check for a Trash`() async throws {
        defer { try? files.removeItem(at: root) }
        try make(bundle)
        let info = bundle.appending(path: "Contents/Info.plist")
        let trash = Trash { try? FileManager.default.removeItem(at: info) }
        let part = UninstallBundle(url: bundle, home: home, trash: trash)
        #expect(await !part.moveAppToTrash())
        #expect(!files.fileExists(atPath: info.path))
        #expect(files.fileExists(atPath: bundle.path))
        #expect(trash.calls.withLock { $0 }.isEmpty)
    }

    enum Change: CaseIterable {
        case moved, replaced, linked, identifier, missingInfo, linkedInfo
    }

    @Test(arguments: Change.allCases)
    func `the copy is checked again immediately before the move`(change: Change) async throws {
        defer { try? files.removeItem(at: root) }
        try make(bundle)
        let trash = Trash()
        let part = UninstallBundle(url: bundle, home: home, trash: trash)
        #expect(await part.app() == .moves)
        let other = home.appending(path: "Other.app")
        let info = bundle.appending(path: "Contents/Info.plist")
        switch change {
        case .moved, .replaced, .linked:
            try files.moveItem(at: bundle, to: other)
            if change == .replaced {
                try make(bundle)
            }
            if change == .linked {
                try files.createSymbolicLink(at: bundle, withDestinationURL: other)
            }
        case .identifier: try make(bundle, id: "other")
        case .missingInfo: try files.removeItem(at: info)
        case .linkedInfo:
            try files.moveItem(at: info, to: other)
            try files.createSymbolicLink(at: info, withDestinationURL: other)
        }
        #expect(await !part.moveAppToTrash())
        #expect(trash.calls.withLock { $0 }.isEmpty)
        #expect(files.fileExists(atPath: bundle.path) == (change != .moved))
    }
}
