// SPDX-License-Identifier: Apache-2.0

/// An IPv4 or IPv6 address, kept as its bytes.
public struct InternetAddress: Sendable, Hashable {
    /// The two kinds of address.
    public enum Family: String, Sendable, Codable, Hashable, CaseIterable {
        /// Four bytes.
        case ipv4
        /// Sixteen bytes.
        case ipv6
    }

    /// Which kind of address this is.
    public let family: Family

    private let high: UInt64
    private let low: UInt64

    private init(family: Family, high: UInt64, low: UInt64) {
        self.family = family
        self.high = high
        self.low = low
    }

    /// Makes an IPv4 address from its four bytes, in the order they are written.
    public static func ipv4(_ first: UInt8, _ second: UInt8, _ third: UInt8, _ fourth: UInt8) -> InternetAddress {
        let value = [first, second, third, fourth].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        return InternetAddress(family: .ipv4, high: 0, low: value)
    }

    /// Makes an IPv6 address from its first and last eight bytes, most significant byte first.
    public static func ipv6(high: UInt64, low: UInt64) -> InternetAddress {
        InternetAddress(family: .ipv6, high: high, low: low)
    }

    /// Makes an address from four or sixteen bytes, most significant first. Any other length is not an address.
    public init?(octets: some Collection<UInt8>) {
        switch octets.count {
        case 4:
            self.init(family: .ipv4, high: 0, low: octets.reduce(UInt64(0)) { $0 << 8 | UInt64($1) })
        case 16:
            self.init(
                family: .ipv6,
                high: octets.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) },
                low: octets.dropFirst(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            )
        default:
            return nil
        }
    }

    /// The address as four or sixteen bytes, most significant first.
    public var octets: [UInt8] {
        switch family {
        case .ipv4: Self.bytes(of: low).suffix(4)
        case .ipv6: Self.bytes(of: high) + Self.bytes(of: low)
        }
    }

    private static func bytes(of value: UInt64) -> [UInt8] {
        stride(from: 56, through: 0, by: -8).map { UInt8(truncatingIfNeeded: value >> UInt64($0)) }
    }
}

extension InternetAddress: Codable {
    /// Decodes an address from an array of four or sixteen bytes.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let address = try InternetAddress(octets: container.decode([UInt8].self)) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "An address is four or sixteen bytes."
            )
        }
        self = address
    }

    /// Encodes the address as an array of its bytes.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(octets)
    }
}
