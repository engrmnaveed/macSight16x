// SPDX-License-Identifier: Apache-2.0

/// Whose processes a connection provider can see.
public enum ProcessScope: String, Sendable, Codable, Hashable, CaseIterable {
    /// Only processes of the logged-in account. System services and other people's software are not seen.
    case sameUser
    /// Every process on the Mac.
    case allProcesses
}
