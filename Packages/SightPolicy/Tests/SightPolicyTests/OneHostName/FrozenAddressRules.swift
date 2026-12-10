// SPDX-License-Identifier: Apache-2.0

// Frozen copies of the address rules as they were before M2-09 gave "this Mac" one definition: `AddressClass` in
// `SightNet`, and the policy's two ranges with its reading of IPv4-mapped addresses. They are here only so that the
// differential test (`OneHostNameDifferentialTests`) can hold the new definition to every answer the old ones gave.
// They go once this ships: when the pull request that made the definition one has merged, its review is done, and a
// release has carried it. Nothing outside this test target may use them.

import SightNet

/// `InternetAddress.addressClass` in `SightNet`, as merged with the public suffix rules (pull request 69).
enum FrozenAddressClass: Equatable {
    case thisMacOnly
    case unspecified
    case other

    init(_ address: InternetAddress) {
        let octets = address.octets
        switch address.family {
        case .ipv4:
            self = Self.ofIPv4(octets)
        case .ipv6:
            if octets.prefix(15).allSatisfy({ $0 == 0 }) {
                switch octets[15] {
                case 1: self = .thisMacOnly
                case 0: self = .unspecified
                default: self = .other
                }
                return
            }
            if octets.prefix(10).allSatisfy({ $0 == 0 }), octets[10] == 0xFF, octets[11] == 0xFF {
                self = Self.ofIPv4(octets.suffix(4))
                return
            }
            self = .other
        }
    }

    private static func ofIPv4(_ octets: some Collection<UInt8>) -> FrozenAddressClass {
        if octets.first == 127 {
            return .thisMacOnly
        }
        return octets.allSatisfy { $0 == 0 } ? .unspecified : .other
    }
}

/// `AddressRange.thisMacAsDestination` and `AddressRange.thisMacAsSource` in `SightPolicy`, with the policy's own
/// reading of an address (`PolicyAddress`: an IPv4-mapped address read as IPv4) and its block test, as merged with the
/// policy model and the inbound fix (pull request 66).
enum FrozenThisMac {
    struct Block {
        let family: InternetAddress.Family
        let length: UInt8
        let high: UInt64
        let low: UInt64
    }

    static let destination: [Block] = [
        Block(family: .ipv4, length: 8, high: 0, low: 0x7F00_0000),
        Block(family: .ipv4, length: 32, high: 0, low: 0),
        Block(family: .ipv6, length: 128, high: 0, low: 1),
        Block(family: .ipv6, length: 128, high: 0, low: 0),
    ]

    static let source: [Block] = [
        Block(family: .ipv4, length: 8, high: 0, low: 0x7F00_0000),
        Block(family: .ipv6, length: 128, high: 0, low: 1),
    ]

    /// The address as the policy compared it: its family and two words, an IPv4-mapped address read as IPv4.
    static func read(_ address: InternetAddress) -> Block {
        var high: UInt64 = 0
        var low: UInt64 = 0
        for (index, byte) in address.octets.enumerated() {
            if address.family == .ipv6, index < 8 {
                high = high << 8 | UInt64(byte)
            } else {
                low = low << 8 | UInt64(byte)
            }
        }
        if address.family == .ipv6, high == 0, low >> 32 == 0xFFFF {
            return Block(family: .ipv4, length: 32, high: 0, low: low & 0xFFFF_FFFF)
        }
        return Block(family: address.family, length: address.family == .ipv4 ? 32 : 128, high: high, low: low)
    }

    static func contains(_ block: Block, _ address: InternetAddress) -> Bool {
        let read = read(address)
        return read.family == block.family && read.high & highMask(read.family, block.length) == block.high
            && read.low & lowMask(read.family, block.length) == block.low
    }

    static func isThisMacAsDestination(_ address: InternetAddress) -> Bool {
        destination.contains { contains($0, address) }
    }

    static func isThisMacAsSource(_ address: InternetAddress) -> Bool {
        source.contains { contains($0, address) }
    }

    private static func highMask(_ family: InternetAddress.Family, _ length: UInt8) -> UInt64 {
        guard family == .ipv6 else { return 0 }
        return mask(width: 64, bits: min(length, 64))
    }

    private static func lowMask(_ family: InternetAddress.Family, _ length: UInt8) -> UInt64 {
        switch family {
        case .ipv4: mask(width: 32, bits: min(length, 32))
        case .ipv6: mask(width: 64, bits: length > 64 ? length - 64 : 0)
        }
    }

    private static func mask(width: UInt8, bits: UInt8) -> UInt64 {
        guard bits > 0 else { return 0 }
        let field: UInt64 = width == 64 ? ~0 : (1 << UInt64(width)) - 1
        return field & ~((1 << UInt64(width - bits)) &- 1)
    }
}
