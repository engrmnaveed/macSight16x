// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rule for which working directories are projects (decision #60 d, actors-and-agents §4).
///
/// A working directory is a project unless it is `/`, the home folder itself or a folder macOS owns. A path that
/// cannot name a folder identifies nothing: one that was cut, is not absolute, has a NUL, or has an empty, `.` or `..`
/// component is not known. There is no repository detection: finding one would mean checking files at paths built from
/// observed text. Nothing is read from a disk: the rule compares text.
///
/// The rule holds the home folder's path, which is private: it prints as a fixed placeholder.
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
            if location.components.isEmpty {
                return .noProject(.root)
            }
            if location == home {
                return .noProject(.home)
            }
            if MacOSFolders.contains(location.components, home: home.components) {
                return .noProject(.ownedByMacOS)
            }
            return .project(ProjectFolder(path: path, location: location))
        }
    }
}
