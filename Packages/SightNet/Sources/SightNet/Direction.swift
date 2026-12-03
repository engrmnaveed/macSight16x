// SPDX-License-Identifier: Apache-2.0

/// Which side opened a connection.
public enum Direction: String, Sendable, Codable, Hashable, CaseIterable {
    /// A process on this Mac opened it.
    case outbound
    /// Something else opened it to a process on this Mac.
    case inbound
}
