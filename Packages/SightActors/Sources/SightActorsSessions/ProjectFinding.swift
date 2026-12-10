// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What is known of the project of a working directory.
///
/// "No project" and "not known" are different statements: a session that works in the home folder has no project, and
/// one whose working directory was not read has an unknown one (architecture §16.3).
public enum ProjectFinding: Sendable, Hashable {
    /// The working directory is a project.
    case project(ProjectFolder)

    /// The working directory is known and is not a project, and why.
    case noProject(NoProjectReason)

    /// The working directory is not known: the provider cannot read it or did not, or what it gave cannot name a
    /// folder (a path that was cut, relative or ambiguous).
    case notKnown(UnknownReason)

    /// The project's folder, if this is a project.
    public var folder: ProjectFolder? {
        if case let .project(folder) = self {
            folder
        } else {
            nil
        }
    }
}

/// Why a known working directory is not a project.
public enum NoProjectReason: String, Sendable, Hashable, Codable, CaseIterable {
    /// The root folder `/`, which every program without a place of its own has.
    case root

    /// The home folder itself, compared with the app's own byte for byte. What is inside it can be a project.
    case home

    /// A folder macOS keeps or makes for its own use (`MacOSFolders`).
    case ownedByMacOS
}
