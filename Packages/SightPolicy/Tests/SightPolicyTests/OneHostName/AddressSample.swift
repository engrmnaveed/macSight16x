// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Addresses to try: every first byte of IPv4 with chosen others, each also as an IPv4-mapped, an IPv4-compatible
/// and a NAT64 IPv6 address; every bit flipped and every byte value in every place of the IPv6 addresses that
/// matter; and seeded random addresses. The probe behind the plan ran all of 0.0.0.0/8 and 127.0.0.0/8 as well.
enum AddressSample {
    static let all: [InternetAddress] = {
        var addresses: [InternetAddress] = []
        let picks: [UInt8] = [0, 1, 127, 255]
        for first in UInt8.min ... UInt8.max {
            for second in picks {
                for third in picks {
                    for fourth in picks {
                        addresses.append(.ipv4(first, second, third, fourth))
                        let bits = UInt64(first) << 24 | UInt64(second) << 16 | UInt64(third) << 8 | UInt64(fourth)
                        addresses.append(.ipv6(high: 0, low: 0xFFFF_0000_0000 | bits))
                        addresses.append(.ipv6(high: 0, low: bits))
                        addresses.append(.ipv6(high: 0x0064_FF9B_0000_0000, low: bits))
                    }
                }
            }
        }
        let bases: [(UInt64, UInt64)] = [
            (0, 0), (0, 1), (0, 0xFFFF_0000_0000), (0, 0xFFFF_7F00_0001), (0, 0x7F00_0001),
            (0x0064_FF9B_0000_0000, 0x7F00_0001), (0x0064_FF9B_0000_0000, 0), (0xFE80_0000_0000_0000, 1),
        ]
        for (high, low) in bases {
            addresses.append(.ipv6(high: high, low: low))
            for bit in UInt64(0) ..< 64 {
                addresses.append(.ipv6(high: high ^ (1 << bit), low: low))
                addresses.append(.ipv6(high: high, low: low ^ (1 << bit)))
            }
            for place in 0 ..< 16 {
                for value in UInt8.min ... UInt8.max {
                    var octets = InternetAddress.ipv6(high: high, low: low).octets
                    octets[place] = value
                    if let address = InternetAddress(octets: octets) {
                        addresses.append(address)
                    }
                }
            }
        }
        var random = SeededRandom(seed: 0xADD5)
        for _ in 0 ..< 10000 {
            let value = random.next()
            addresses.append(.ipv4(
                UInt8(truncatingIfNeeded: value >> 24),
                UInt8(truncatingIfNeeded: value >> 16),
                UInt8(truncatingIfNeeded: value >> 8),
                UInt8(truncatingIfNeeded: value)
            ))
            let high = random.below(4) == 0 ? random.next() : 0
            let low = random.below(2) == 0
                ? random.next()
                : (random.next() & 0xFFFF_FFFF) | (random.below(2) == 0 ? 0xFFFF_0000_0000 : 0)
            addresses.append(.ipv6(high: high, low: low))
        }
        return addresses
    }()
}
