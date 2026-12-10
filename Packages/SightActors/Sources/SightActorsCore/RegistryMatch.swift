// SPDX-License-Identifier: Apache-2.0

/// A registry entry a process runs, and the kind of rule that recognized it.
public struct RegistryMatch: Sendable, Hashable {
    /// The entry.
    public let entry: RegistryEntry

    /// The kind of rule that matched.
    public let rule: MatchRule
}
