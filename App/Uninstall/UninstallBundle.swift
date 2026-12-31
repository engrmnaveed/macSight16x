// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightExplain

/// What the filesystem and the account allow. A test supplies a Trash of its own.
protocol UninstallTrash: Sendable {
    func isReadOnly(_ url: URL) -> Bool
    func mayRemove(_ url: URL) -> Bool
    func hasTrash(_ url: URL) -> Bool
    func move(_ url: URL) throws
}

struct SystemTrash: UninstallTrash {
    func isReadOnly(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    func mayRemove(_ url: URL) -> Bool {
        FileManager.default.isDeletableFile(atPath: url.path)
    }

    /// Ask about the Trash for this item without making a folder or trying a move.
    func hasTrash(_ url: URL) -> Bool {
        var relation = FileManager.URLRelationship.other
        do {
            try FileManager.default.getRelationship(
                &relation, of: .trashDirectory, in: .userDomainMask, toItemAt: url
            )
            return relation == .other
        } catch {
            return false
        }
    }

    func move(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }
}

/// Resolve the enclosing folders once at launch. An update in the same bundle is still the Sight the person
/// asked to remove. A link at the bundle itself or another bundle replacing it must stay.
struct UninstallBundle: Sendable {
    private let url: URL
    private let home: URL
    private let trash: any UninstallTrash
    private let original: Identity?

    init(url: URL, home: URL, trash: any UninstallTrash) {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath()
        self.url = parent.appending(component: url.lastPathComponent, directoryHint: .notDirectory)
        self.home = home.resolvingSymlinksInPath()
        self.trash = trash
        original = Identity(self.url)
    }

    @concurrent
    func app() async -> UninstallApp {
        guard isOurs else { return .staysForThisAccount }
        if trash.isReadOnly(url) {
            return .staysReadOnly
        }
        guard trash.mayRemove(url) else { return .staysForThisAccount }
        guard trash.hasTrash(url) else { return .staysWithoutTrash }
        return url.pathComponents.starts(with: home.pathComponents) ? .moves : .movesForEveryAccount
    }

    @concurrent
    func moveAppToTrash() async -> Bool {
        guard await app().canMove, isOurs else { return false }
        do {
            try trash.move(url)
            return true
        } catch {
            return false
        }
    }

    /// Read the identifier from disk. Bundle can still have the earlier Info.plist in memory.
    private var isOurs: Bool {
        let contents = url.appending(component: "Contents", directoryHint: .notDirectory)
        let info = contents.appending(component: "Info.plist", directoryHint: .notDirectory)
        guard let original, Identity(url) == original, Identity(contents) != nil,
              Identity(info, kind: S_IFREG) != nil,
              let data = FileManager.default.contents(atPath: info.path),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return false }
        return values["CFBundleIdentifier"] as? String == SightProduct.appBundleIdentifier
    }

    private struct Identity: Sendable, Equatable {
        let device: dev_t
        let number: ino_t

        init?(_ url: URL, kind: mode_t = S_IFDIR) {
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == kind else { return nil }
            device = info.st_dev
            number = info.st_ino
        }
    }
}
