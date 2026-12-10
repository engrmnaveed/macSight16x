// SPDX-License-Identifier: Apache-2.0

/// A TLS protocol version as it is written on the wire: two bytes, the first of them 3.
public struct TLSProtocolVersion: RawRepresentable, Sendable, Codable, Hashable, Comparable {
    /// The two bytes, most significant first.
    public let rawValue: UInt16

    /// Makes a version from its two bytes. Only the TLS 1.x family, whose first byte is 3, is a version here.
    public init?(rawValue: UInt16) {
        guard rawValue >> 8 == 3 else { return nil }
        self.rawValue = rawValue
    }

    private init(known rawValue: UInt16) {
        self.rawValue = rawValue
    }

    /// SSL 3.0.
    public static let ssl30 = TLSProtocolVersion(known: 0x0300)
    /// TLS 1.0.
    public static let tls10 = TLSProtocolVersion(known: 0x0301)
    /// TLS 1.1.
    public static let tls11 = TLSProtocolVersion(known: 0x0302)
    /// TLS 1.2 (RFC 8446 §4.1.2 calls 0x0303 the legacy version).
    public static let tls12 = TLSProtocolVersion(known: 0x0303)
    /// TLS 1.3 (RFC 8446 §4.2.1).
    public static let tls13 = TLSProtocolVersion(known: 0x0304)

    /// Orders versions by their two bytes.
    public static func < (lhs: TLSProtocolVersion, rhs: TLSProtocolVersion) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}
