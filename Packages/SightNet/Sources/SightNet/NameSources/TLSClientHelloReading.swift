// SPDX-License-Identifier: Apache-2.0

/// What the first bytes of a TCP connection say about a TLS ClientHello.
///
/// Every answer but `needMoreBytes` is definite: more bytes from the same connection never change it.
public enum TLSClientHelloReading: Sendable, Codable, Hashable {
    /// The connection does not start with a TLS ClientHello.
    case notTLS
    /// The bytes so far start a ClientHello that is not complete yet.
    case needMoreBytes
    /// A complete ClientHello, and what Sight takes from it.
    case clientHello(TLSClientHelloSummary)
    /// The connection starts like a ClientHello but breaks the format.
    case malformed(TLSMalformation)
    /// The ClientHello would take more than `NameSourceLimits.tlsBytesExamined` bytes to read.
    case tooLarge

    /// Whether more bytes can no longer change this answer.
    public var isDefinite: Bool {
        self != .needMoreBytes
    }
}

/// How a connection that starts like a ClientHello breaks the format. Each is fixed and carries nothing from the
/// connection.
public enum TLSMalformation: String, Sendable, Codable, Hashable, CaseIterable {
    /// A record is longer than 2^14 bytes (RFC 8446 §5.1).
    case recordTooLong
    /// A handshake record is empty (RFC 8446 §5.1).
    case emptyRecord
    /// Another record type came before the ClientHello was complete (RFC 8446 §5.1).
    case recordNotHandshake
    /// A later record's version is not 3.x.
    case recordVersion
    /// The ClientHello is shorter than its fixed fields.
    case helloTooShort
    /// The ClientHello does not end where its last record ends (RFC 8446 §5.1).
    case notAlignedWithRecord
    /// The session id is longer than 32 bytes or than what is left.
    case sessionID
    /// The cipher suite list is empty, odd in length or longer than what is left.
    case cipherSuites
    /// The compression method list is empty or longer than what is left.
    case compressionMethods
    /// The extensions block is shorter than 8 bytes, does not end where the ClientHello ends, or does not hold
    /// whole extensions.
    case extensionsBlock
    /// An extension's data runs past the extensions block.
    case extensionData
    /// The server name, ALPN, supported versions or Encrypted Client Hello extension appears twice.
    case repeatedExtension
    /// The server name extension is not one host_name entry that fills it.
    case serverName
    /// The ALPN extension is not a list of non-empty names that fills it.
    case applicationProtocols
    /// The supported versions extension is not a list of two-byte versions that fills it.
    case supportedVersions
    /// The Encrypted Client Hello extension is not an outer one that its fields fill.
    case encryptedClientHello
}
