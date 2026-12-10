// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rule for which working directories are projects (decision #60 d, actors-and-agents §4).
///
/// A working directory is a project unless it is `/`, a home folder itself or a folder macOS owns. The home folders are
/// the person's own and every account's folder directly under `/Users`; what is inside a home folder can be a project,
/// except `Library`, `Applications` and the trash, and the folders macOS makes (`Desktop`, `Documents` and the like)
/// taken as folders. Below the root of a cloud provider's or container's folder in `Library`, a folder is a project.
/// What is macOS's or a home folder's is decided with ASCII letter case folded, and a project's identity stays the
/// exact bytes of its path. A home folder that itself sits inside one of macOS's folders, such as a network home under
/// `/Network/Servers/…` or `/var/root`, gives no project for anything below it.
///
/// A path that cannot name a folder identifies nothing: one that was cut, is not absolute, has a NUL, or has an empty,
/// `.` or `..` component. It is `notKnown`, with the reason `notReported`, which is the nearest reason there is:
/// `UnknownReason` has none for "reported, and not usable", and it is not widened here. There is no repository
/// detection: finding one would mean checking files at paths built from observed text. Nothing is read from a disk: the
/// rule compares text.
///
/// **What the engine passes.** The account's real home folder, as the app itself reports it, never a sandbox
/// container's and never anything observed from another process. The working directory of the root as the provider
/// reports it, each time it does, to `SessionProject`. The rule holds the home folder's path, which is private: it
/// prints as a fixed placeholder. Never log a `ProjectFolder`'s path.
public struct ProjectRule: Sendable, Hashable {
    private let home: FolderPath

    /// Makes the rule for an account whose home folder is `home`, as the app itself reports it (never as observed from
    /// another process). One trailing slash is ignored. Returns `nil` if `home` is not a clean absolute path, or is
    /// `/`.
    public init?(home: String) {
        var bytes = Array(home.utf8)
        if bytes.count > 1, bytes.last == UInt8(ascii: "/") {
            bytes.removeLast()
        }
        guard let path = FolderPath(bytes: bytes), !path.components.isEmpty else { return nil }
        self.home = path
    }

    /// What is known of the project of a working directory a provider reported.
    public func finding(for directory: Observed<ObservedString>) -> ProjectFinding {
        switch directory {
        case let .unknown(reason):
            return .notKnown(reason)
        case let .known(path):
            guard let location = FolderPath(path) else { return .notKnown(.notReported) }
            if let reason = MacOSFolders.reason(for: location.components, home: home.components) {
                return .noProject(reason)
            }
            let parent = Array(location.components.dropLast())
            let parentIsHome = MacOSFolders.isHomeFolder(parent, home: home.components)
            return .project(ProjectFolder(path: path, location: location, parentIsHome: parentIsHome))
        }
    }
}
