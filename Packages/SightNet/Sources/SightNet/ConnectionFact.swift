// SPDX-License-Identifier: Apache-2.0

/// One kind of thing a provider can know about a connection.
public enum ConnectionFact: String, Sendable, Codable, Hashable, CaseIterable {
    /// That the connection happened at all.
    case existence
    /// Which process opened or accepted it.
    case process
    /// The address and port of the other end.
    case remoteAddress
    /// The name of the other end.
    case hostName
    /// How much it carried.
    case bytes
    /// When it started and when it ended.
    case startAndEnd
    /// Which side opened it.
    case direction
}
