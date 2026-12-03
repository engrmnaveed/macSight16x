// SPDX-License-Identifier: Apache-2.0

/// Where a provider got a host name from (architecture §5.2).
public enum NameSource: String, Sendable, Codable, Hashable, CaseIterable {
    /// The connection itself carried the name the program asked for.
    case flow
    /// A DNS answer seen shortly before gave this address.
    case dnsAnswer
    /// The server name in the first bytes of a TLS connection.
    case tlsClientHello
}
