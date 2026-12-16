// SPDX-License-Identifier: Apache-2.0

/// An address and how many of its leading bits count, every bit past them zero: `203.0.113.0/24`, or a single
/// address such as `2001:db8::1`, whose length is its family's width.
public struct AddressPrefix: Sendable, Hashable {
    /// The most UTF-8 bytes address text may have. The longest text there is, an IPv6 address of eight
    /// four-digit groups or six and an IPv4 tail, then `/128`, has 49.
    public static let maximumTextBytes = 64

    /// The address, with every bit past `length` zero.
    public let address: InternetAddress

    /// How many leading bits of `address` count: 0 to 32 for IPv4, 0 to 128 for IPv6.
    public let length: UInt8

    /// Makes a prefix, or returns `nil` if `length` is past the family's width or `address` has a bit set past it.
    public init?(address: InternetAddress, length: UInt8) {
        guard length <= address.family.width, address.cleared(past: length) == address else { return nil }
        self.address = address
        self.length = length
    }

    /// Wraps an address whose bits past `length` are already zero, with a length within its family's width.
    init(checked address: InternetAddress, length: UInt8) {
        self.address = address
        self.length = length
    }

    /// Reads address text strictly: an IPv4 address of four decimal parts, or an IPv6 address in one of the forms of
    /// RFC 4291 §2.2 (`::` once at most, an IPv4 tail allowed), then an optional `/` and prefix length. No zone, no
    /// brackets, no port, no zero before a part's other digits, and nothing before or after. A missing length is the
    /// whole address. Throws the first rule the text breaks.
    public init(text: String) throws(AddressTextRefusal) {
        self = try AddressTextReader.prefix(text)
    }

    /// The prefix written in one form: an IPv4 address in decimal, an IPv6 address as RFC 5952 writes it (lower case,
    /// no zero before a group's other digits, the longest run of two or more zero groups as `::`, the first of equal
    /// runs, and an IPv4-mapped address with its IPv4 tail in decimal), then `/` and the length unless it is the
    /// whole address. Reading it back gives the same prefix.
    public var text: String {
        let written = address.writtenText
        return length == address.family.width ? written : written + "/" + String(length)
    }
}

extension InternetAddress.Family {
    /// How many bits an address of this family has.
    var width: UInt8 {
        switch self {
        case .ipv4: 32
        case .ipv6: 128
        }
    }
}

extension InternetAddress {
    /// This address with every bit past the first `length` cleared. A length past the family's width keeps it all.
    func cleared(past length: UInt8) -> InternetAddress {
        let bits = Int(min(length, family.width))
        let cleared = octets.enumerated().map { index, byte -> UInt8 in
            let kept = bits - index * 8
            if kept >= 8 {
                return byte
            }
            if kept <= 0 {
                return 0
            }
            return byte & ~(UInt8.max >> UInt8(kept))
        }
        return InternetAddress(octets: cleared) ?? self
    }
}
