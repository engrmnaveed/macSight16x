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

    /// The working directory is not known: the provider cannot read it (`notCovered`) or did not (`notReported`).
    /// A path the provider did give, that cannot name a folder (cut, relative or ambiguous), is also `notReported`.
    /// The shared `UnknownReason` has no case for "reported, and not usable", so this is the nearest, and it means
    /// that Sight got no usable directory.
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

    /// A home folder itself: the person's own, or any account's directly under `/Users`. What is inside it can be a
    /// project, apart from what `ownedByMacOS` says.
    case home

    /// A folder macOS keeps or makes for its own use (`MacOSFolders`), whole or as a folder.
    case ownedByMacOS
}
