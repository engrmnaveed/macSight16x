// SPDX-License-Identifier: Apache-2.0

/// What a filter picks from. Some keys belong to one of them only, and are refused in a filter for the other.
public enum FilterSubject: String, Sendable, Hashable, CaseIterable {
    /// The connections list (B5, X4).
    case connections
    /// The packets of a recording (B11).
    case packets
}
