// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What Sight takes from a TLS ClientHello, and nothing else: what is on the wire, not a conclusion about it.
///
/// When the hello carries an Encrypted Client Hello extension, the server name on the wire is either the real
/// destination (the client only signals that it supports ECH, RFC 9849 §6.2) or a public cover name (a real
/// encrypted hello, §6.1). Real ECH is designed to be hard to tell apart from GREASE for an observer that does not
/// know the server's ECH configuration and keeps state for each connection only (§10.10.4); the RFC leaves some
/// differences out of scope, among them the configuration id and the outer server name, and nothing here draws a
/// conclusion from them. Whoever names the flow decides what to say from the connection's own name and the DNS
/// answers seen; where it cannot tell, the words say the name "may" be hidden.
///
/// The random, the session id, the cipher suites, key shares, cookies and every other extension's bytes are read
/// past and never kept.
public struct TLSClientHelloSummary: Sendable, Codable, Hashable {
    /// The server name as it is on the wire, with ASCII letters lowercased, if the program sent one that follows the
    /// name rule. A final dot is kept as sent, though RFC 6066 §3 writes host names without one; the layer that
    /// compares names drops one final dot. Untrusted.
    public var serverName: ObservedString?

    /// Whether the program sent a server name that breaks the name rule, so none is given.
    public var hasUnusableServerName: Bool

    /// Whether the hello carries an Encrypted Client Hello extension (RFC 9849), real or GREASE.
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
        serverName: ObservedString?,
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
