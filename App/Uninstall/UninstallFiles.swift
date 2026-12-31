// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
import SightExplain

/// The places named by the uninstall notice, relative to this account's Library. The record is separate.
struct UninstallFiles: Sendable {
    let library: URL

    @concurrent
    func deleteCaches(using files: FileManager = .default) async -> Set<UninstallLeftover> {
        let caches = UninstallLeftover.allCases.filter { $0 != .settings }
        for item in caches {
            _ = remove(item, using: files)
        }
        return Set(caches.filter { entry($0) != .missing })
    }

    /// Call only once pending writes have finished, reporting `.settings` instead if that is unknown.
    /// Remove the persistent domain, including the updater's keys, before removing any file still there.
    /// Never let a preferences service write through a link.
    @MainActor
    func deleteSettings(
        synchronize: (String) -> Bool, removeDomain: (String) -> Void, isEmpty: (String) -> Bool
    ) -> Bool {
        switch entry(.settings) {
        case .link:
            guard remove(.settings) else { return false }
        case .missing, .file: break
        case .folder, .unknown: return false
        }
        let name = SightProduct.appBundleIdentifier
        guard synchronize(name) else { return false }
        removeDomain(name)
        return synchronize(name) && remove(.settings) && isEmpty(name) && entry(.settings) == .missing
    }

    /// FileManager removes a tree without following its links. Only the cache folders may be trees.
    private func remove(_ item: UninstallLeftover, using files: FileManager = .default) -> Bool {
        let kind = entry(item)
        switch kind {
        case .missing: return true
        case .unknown: return false
        case .folder where item == .cookies || item == .settings: return false
        case .folder, .file, .link: break
        }
        let path = library.appending(path: item.pathInLibrary, directoryHint: .notDirectory).path
        try? files.removeItem(atPath: path)
        return entry(item) == .missing
    }

    private enum Entry {
        case folder, file, link, missing, unknown

        init(_ url: URL) {
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                self = errno == ENOENT ? .missing : .unknown
                return
            }
            self = switch info.st_mode & S_IFMT {
            case S_IFDIR: .folder
            case S_IFREG: .file
            case S_IFLNK: .link
            default: .unknown
            }
        }
    }

    /// A link at the last name is itself ours. One higher up, such as at Caches, is neither removed nor traversed.
    private func entry(_ item: UninstallLeftover) -> Entry {
        var url = library
        for component in item.pathInLibrary.split(separator: "/") {
            switch Entry(url) {
            case .folder: url.append(component: String(component), directoryHint: .notDirectory)
            case .missing: return .missing
            case .link, .file, .unknown: return .unknown
            }
        }
        return Entry(url)
    }
}
