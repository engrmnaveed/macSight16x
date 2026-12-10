// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A folder that is a project: a session's working directory that is not `/`, a home folder or a folder macOS owns.
///
/// Only `ProjectRule` makes one. Two folders are the same project exactly when their paths are the same bytes: no
/// resolving of links, no folding of letter case and no Unicode normalization, since nothing is read from a disk. The
/// path is untrusted text. The store keeps it for 30 days (security-privacy §4); nothing shows it by default and
/// nothing logs it, and printing a folder gives a fixed placeholder. **Never log `path`**: it is a private path.
public struct ProjectFolder: Sendable, Hashable {
    /// The path as observed. Untrusted: never build a path, a pattern or a command from it, and never log it.
    public let path: ObservedString

    let location: FolderPath

    /// Whether the folder that holds it is a home folder, as the rule that made this project found. Not part of its
    /// identity.
    let parentIsHome: Bool

    /// The folder's own name as it may be shown on screen, or `nil` if nothing readable is left of it. Display only.
    public var name: String? {
        FolderPath.displayName(of: location.components.last)
    }

    /// The folder that holds it, as it may be shown, or `nil` if there is none to show: the folder is directly under
    /// `/`, or nothing readable is left of the parent's name. A home folder is a case of its own, never the account's
    /// name. Display only.
    public var parent: ProjectParent? {
        if parentIsHome {
            return .homeFolder
        }
        return FolderPath.displayName(of: location.components.dropLast().last).map(ProjectParent.named)
    }

    /// Whether the two are the same folder: the same bytes.
    public static func == (lhs: ProjectFolder, rhs: ProjectFolder) -> Bool {
        lhs.location == rhs.location
    }

    /// Hashes the bytes of the path.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(location)
    }
}
