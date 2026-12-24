// SPDX-License-Identifier: Apache-2.0

/// Why a copy of Sight cannot be updated from inside. `UpdateText.limit(_:)` has the line for each.
public enum UpdateLimit: Sendable, Hashable, CaseIterable {
    /// The copy has no address to ask and no key to check an answer with: only a release has them.
    case builtFromSource
    /// The copy runs from the disk image it came in, or from the read-only place where macOS can run an app that was
    /// downloaded and not moved. Nothing can be put in its place there.
    case notInApplications
}
