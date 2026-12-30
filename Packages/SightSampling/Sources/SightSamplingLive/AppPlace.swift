// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Where a path on the disk leads, through any link.
///
/// A path is spelled as the kernel spells it: links followed, letter case as on the disk, and one spelling for a folder
/// that can be reached by two. The path of a running program comes in this spelling, and the two are compared byte for
/// byte. No program runs under a link's own path, so that is never where a path leads.
enum AppPlace: Equatable {
    /// To something that is there.
    case found(String)

    /// To where Sight may not look, so that nobody can say whether anything is there. The path is the kernel's as far
    /// as Sight can look, and from there on as it was given.
    case closed(String)

    var path: String {
        switch self {
        case let .found(path), let .closed(path): path
        }
    }

    /// Follows a path, or gives `nil` where nothing is there, or links lead round in a circle.
    init?(_ url: URL) {
        self.init(url, linksLeft: 32)
    }

    private init?(_ url: URL, linksLeft: Int) {
        let values: URLResourceValues
        do {
            values = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.canonicalPathKey, .isSymbolicLinkKey])
        } catch {
            guard !Self.saysNothingIsThere(error), url.pathComponents.count > 1,
                  let folder = AppPlace(url.deletingLastPathComponent(), linksLeft: linksLeft)
            else { return nil }
            self = .closed((folder.path == "/" ? "" : folder.path) + "/" + url.lastPathComponent)
            return
        }
        if values.isSymbolicLink == false, let path = values.canonicalPath {
            self = .found(path)
            return
        }
        // A link that leads to nothing, or to where Sight cannot look, is left as it is when links are followed. So it
        // is asked where it leads.
        guard linksLeft > 0,
              let target = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])
        else { return nil }
        self.init(target, linksLeft: linksLeft - 1)
    }

    /// A path at which nothing is, spelled as the kernel would: as far as there still is something, and from there on
    /// as it was given. `nil` where something is there, if only a link that leads to nothing: what ran there ran under
    /// another path, and nobody can say which. `nil` too where Sight cannot tell.
    static func gone(_ url: URL) -> String? {
        // Made anew, since a URL can keep what was read of it before.
        let url = URL(filePath: url.path)
        guard url.pathComponents.count > 1 else { return nil }
        do {
            _ = try url.resourceValues(forKeys: [.isSymbolicLinkKey])
            return nil
        } catch {
            guard saysNothingIsThere(error) else { return nil }
        }
        let folder = url.deletingLastPathComponent()
        guard let above = AppPlace(folder)?.path ?? gone(folder) else { return nil }
        return (above == "/" ? "" : above) + "/" + url.lastPathComponent
    }

    /// Whether an error says that nothing has this path. Any other leaves that open, as where macOS keeps Sight out of
    /// a folder.
    private static func saysNothingIsThere(_ error: any Error) -> Bool {
        let cause = (error as NSError).userInfo[NSUnderlyingErrorKey] as? POSIXError
        return (error as? CocoaError)?.code == .fileReadNoSuchFile || cause?.code == .ENOENT || cause?.code == .ENOTDIR
    }
}
