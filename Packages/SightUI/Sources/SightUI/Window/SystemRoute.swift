// SPDX-License-Identifier: Apache-2.0

/// Which page of the System section is shown: the overview (B16) or the CPU detail (B17), which has a back button to
/// the overview.
public enum SystemRoute: Sendable, Hashable, Codable {
    /// The panels and the table of top users (B16).
    case overview
    /// The CPU detail (B17).
    case cpu
}
