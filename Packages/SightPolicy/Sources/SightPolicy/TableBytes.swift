// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet

// How identifiers and addresses are laid out in a record: an identifier as its 16 bytes in order, an address in
// 16 bytes most significant first (IPv4 in the first four, the other twelve zero).

/// An identifier's bytes as two words, most significant first, for ordering records.
struct UUIDWords: Hashable {
    let high: UInt64
    let low: UInt64

    init(_ uuid: UUID) {
        let bytes = UUIDWords.bytes(uuid)
        high = bytes[0 ..< 8].reduce(0) { $0 << 8 | UInt64($1) }
        low = bytes[8 ..< 16].reduce(0) { $0 << 8 | UInt64($1) }
    }

    static func bytes(_ uuid: UUID) -> [UInt8] {
        let value = uuid.uuid
        return [
            value.0, value.1, value.2, value.3, value.4, value.5, value.6, value.7,
            value.8, value.9, value.10, value.11, value.12, value.13, value.14, value.15,
        ]
    }

    /// The identifier made of 16 bytes, or `nil` for any other count.
    static func uuid(_ bytes: [UInt8]) -> UUID? {
        guard bytes.count == 16 else { return nil }
        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    /// The identifier whose bytes are all zero: a scope that came from the registry has it.
    static let zero = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
}

extension ByteWriter {
    mutating func uuid(_ value: UUID) {
        append(UUIDWords.bytes(value))
    }

    /// An address in 16 bytes, most significant first; IPv4 in the first four.
    mutating func address(_ value: PolicyAddress) {
        switch value.family {
        case .ipv4:
            bigEndian(value.low, 4)
            zeros(12)
        case .ipv6:
            bigEndian(value.high, 8)
            bigEndian(value.low, 8)
        }
    }
}

extension ByteReader {
    func uuid(_ offset: Int) throws(TableRefusal) -> UUID {
        guard let value = try UUIDWords.uuid(array(offset, 16)) else { throw .truncated }
        return value
    }

    /// The address of `family` in the 16 bytes at `offset`, or `nil` if an IPv4 address has a byte set past its four.
    func address(_ offset: Int, family: InternetAddress.Family) throws(TableRefusal) -> PolicyAddress? {
        switch family {
        case .ipv4:
            guard try isZero(offset + 4, 12) else { return nil }
            return try PolicyAddress(family: .ipv4, high: 0, low: bigEndian(offset, 4))
        case .ipv6:
            return try PolicyAddress(family: .ipv6, high: bigEndian(offset, 8), low: bigEndian(offset + 8, 8))
        }
    }
}

/// A block of addresses as the table holds it: what `AddressRange` holds, in the form it compares.
struct TableBlock: Hashable {
    let family: InternetAddress.Family
    let length: UInt8
    let prefix: PolicyAddress

    init(_ range: AddressRange) {
        family = range.family
        length = range.length
        prefix = range.prefix
    }

    /// The block with this family, length and prefix, if `AddressRange` holds it in exactly that form: a length its
    /// family allows, no bit set past it, and not an IPv6 block that `AddressRange` holds as the IPv4 block it maps.
    init?(family: InternetAddress.Family, length: UInt8, prefix: PolicyAddress) {
        guard prefix.family == family,
              let range = try? AddressRange(prefix: prefix.internetAddress, length: length),
              range.family == family, range.length == length, range.prefix == prefix
        else { return nil }
        self.family = family
        self.length = length
        self.prefix = prefix
    }

    /// The block's order after the words before it: family, prefix, length.
    func order(after first: UInt64, then rest: (UInt64, UInt64) = (0, 0)) -> TableOrder {
        TableOrder(
            first: first,
            second: UInt64(family.tableCode),
            third: prefix.high,
            fourth: prefix.low,
            fifth: UInt64(length) << 32 | rest.0,
            sixth: rest.1
        )
    }
}

extension PolicyAddress {
    /// Whether the address is in its one form: not an IPv4-mapped IPv6 address, which matching reads as IPv4.
    var isCanonical: Bool {
        PolicyAddress(internetAddress) == self
    }
}
