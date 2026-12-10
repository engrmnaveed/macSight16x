// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Which identifier each project folder was given.
///
/// An identifier is random and assigned at a folder's first sight. It is never a hash of the path: a hash would carry
/// something derived from a private path into the policy export (decision #60 d). The generator is passed in, so the
/// ledger itself reads no source of randomness. This value is the rule; keeping it across launches is the store's
/// (M2-07), which holds the paths for 30 days (security-privacy §4).
public struct ProjectLedger: Sendable, Hashable {
    /// How often a generator may repeat an identifier already given to another folder before the ledger gives up.
    static let attempts = 8

    private var assigned: [ProjectFolder: ProjectID] = [:]
    private var inUse: Set<ProjectID> = []

    /// Makes an empty ledger.
    public init() {}

    /// The identifier a folder was given, or `nil` if the ledger has not seen it.
    public func identifier(of folder: ProjectFolder) -> ProjectID? {
        assigned[folder]
    }

    /// The folder's identifier: the one it has, or else a new one from `makeIdentifier`, given at its first sight.
    ///
    /// Two folders never share an identifier, since a scope given to one project would then cover both. If the
    /// generator gives one already in use, it is asked again, and after a few repeats the answer is `nil`, with nothing
    /// assigned.
    public mutating func identifier(for folder: ProjectFolder, makeIdentifier: () -> ProjectID) -> ProjectID? {
        if let existing = assigned[folder] {
            return existing
        }
        for _ in 0 ..< Self.attempts {
            let candidate = makeIdentifier()
            if inUse.insert(candidate).inserted {
                assigned[folder] = candidate
                return candidate
            }
        }
        return nil
    }

    /// Forgets a folder and its identifier, so that the ledger stays as small as what still uses it. A later sighting
    /// of the folder gets a new identifier; keeping one across that is the store's (M2-07).
    public mutating func forget(_ folder: ProjectFolder) {
        guard let identifier = assigned.removeValue(forKey: folder) else { return }
        inUse.remove(identifier)
    }
}
