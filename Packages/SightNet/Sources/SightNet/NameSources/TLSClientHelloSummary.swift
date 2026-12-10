// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What Sight takes from a TLS ClientHello, and nothing else.
///
/// The random, the session id, the cipher suites, key shares, cookies and every other extension's bytes are read
/// past and never kept.
public struct TLSClientHelloSummary: Sendable, Codable, Hashable {
    /// The server name the program sent, if it sent one that follows the name rule.
    public var serverName: TLSServerName?

    /// Whether the program sent a server name that breaks the name rule, so none is given.
    public var hasUnusableServerName: Bool

    /// Whether the hello carries an Encrypted Client Hello extension (RFC 9849).
    public var offersEncryptedClientHello: Bool

    /// The ALPN protocol names offered that are printable ASCII without spaces, at most
    /// `NameSourceLimits.tlsProtocolNamesKept`, in the order sent. Untrusted.
    public var applicationProtocols: [ObservedString]

    /// How many ALPN protocol names were offered and not kept.
    public var applicationProtocolsNotKept: Int

    /// The highest TLS version offered, if the hello offers one Sight can name.
    public var highestVersion: TLSProtocolVersion?

    /// Makes a summary from its parts.
    public init(
        serverName: TLSServerName?,
        hasUnusableServerName: Bool,
        offersEncryptedClientHello: Bool,
        applicationProtocols: [ObservedString],
        applicationProtocolsNotKept: Int,
        highestVersion: TLSProtocolVersion?
    ) {
        self.serverName = serverName
        self.hasUnusableServerName = hasUnusableServerName
        self.offersEncryptedClientHello = offersEncryptedClientHello
        self.applicationProtocols = applicationProtocols
        self.applicationProtocolsNotKept = applicationProtocolsNotKept
        self.highestVersion = highestVersion
    }
}
