// SPDX-License-Identifier: Apache-2.0

import SightNet

/// A block of addresses: a prefix and how many of its leading bits must match.
///
/// The prefix's bits past its length must be zero; anything else is refused, so one block has one form. A block
/// inside `::ffff:0:0/96` with a length of 96 or more is held as the IPv4 block it maps, because an IPv4-mapped
/// address is compared as its IPv4 address. A shorter IPv6 block that contains `::ffff:0:0/96`, such as `::/0`, does
/// not cover IPv4-mapped addresses for the same reason. Nothing else is translated: `64:ff9b::/96` stays IPv6.
public struct AddressRange: Sendable, Hashable, Codable {
    /// The family the block belongs to.
    public let family: InternetAddress.Family

    /// How many leading bits an address must share with the prefix: 0 to 32 for IPv4, 0 to 128 for IPv6.
    public let length: UInt8

    /// The prefix, with every bit past `length` zero.
    let prefix: PolicyAddress

    /// Makes a block from a prefix and a length, refusing a length longer than the family's address or a prefix with
    /// bits set past its length.
    public init(prefix address: InternetAddress, length: UInt8) throws(ModelRefusal) {
        let width: UInt8 = address.family == .ipv4 ? 32 : 128
        guard length <= width else { throw .prefixLengthTooLong }
        let raw = PolicyAddress(unmapped: address)
        guard raw.high & ~Self.highMask(raw.family, length) == 0, raw.low & ~Self.lowMask(raw.family, length) == 0
        else { throw .hostBitsSet }
        let mapped = PolicyAddress(address)
        if length >= 96, mapped.family != raw.family {
            family = .ipv4
            self.length = length - 96
            prefix = mapped
        } else {
            family = raw.family
            self.length = length
            prefix = raw
        }
    }

    /// The block that holds exactly one address.
    public init(exactly address: InternetAddress) {
        let mapped = PolicyAddress(address)
        family = mapped.family
        length = mapped.family == .ipv4 ? 32 : 128
        prefix = mapped
    }

    /// This Mac as the far end of an outbound flow: loopback (`127.0.0.0/8`, `::1/128`) and the unspecified
    /// addresses (`0.0.0.0`, `::`), which reach this Mac when a program connects to them. The blocks of
    /// `AddressClass.blocks` that are this Mac outbound, in their order.
    public static let thisMacAsDestination: [AddressRange] = blocks(thisMacAsFarEndOf: .outbound)

    /// This Mac as the far end of an inbound flow: loopback alone. A packet whose source is the unspecified address
    /// comes from the network, such as a DHCP client's. The blocks of `AddressClass.blocks` that are this Mac
    /// inbound, in their order.
    public static let thisMacAsSource: [AddressRange] = blocks(thisMacAsFarEndOf: .inbound)

    /// This Mac as the far end of a flow in `direction`: `thisMacAsDestination` outbound, `thisMacAsSource` inbound.
    public static func thisMac(_ direction: Direction) -> [AddressRange] {
        switch direction {
        case .outbound: thisMacAsDestination
        case .inbound: thisMacAsSource
        }
    }

    /// The blocks of the address classes that are this Mac as the far end of a flow in `direction`.
    private static func blocks(thisMacAsFarEndOf direction: Direction) -> [AddressRange] {
        AddressClass.blocks.filter { $0.addressClass.isThisMac(asFarEndOf: direction) }.map { block in
            let first = PolicyAddress(unmapped: block.first)
            return AddressRange(checked: first.family, length: block.length, high: first.high, low: first.low)
        }
    }

    private init(checked family: InternetAddress.Family, length: UInt8, high: UInt64, low: UInt64) {
        self.family = family
        self.length = length
        prefix = PolicyAddress(family: family, high: high, low: low)
    }

    /// The first address of the block, as a provider would report it.
    public var first: InternetAddress {
        prefix.internetAddress
    }

    /// Whether the block holds an address. An IPv4-mapped address is read as its IPv4 address first.
    public func contains(_ address: InternetAddress) -> Bool {
        contains(PolicyAddress(address))
    }

    /// Whether the block holds an address: the families are equal and the first `length` bits are equal.
    func contains(_ address: PolicyAddress) -> Bool {
        address.family == family
            && address.high & Self.highMask(family, length) == prefix.high
            && address.low & Self.lowMask(family, length) == prefix.low
    }

    /// The bits of the high word a block of this length fixes.
    static func highMask(_ family: InternetAddress.Family, _ length: UInt8) -> UInt64 {
        guard family == .ipv6 else { return 0 }
        return mask(width: 64, bits: min(length, 64))
    }

    /// The bits of the low word a block of this length fixes.
    static func lowMask(_ family: InternetAddress.Family, _ length: UInt8) -> UInt64 {
        switch family {
        case .ipv4: mask(width: 32, bits: min(length, 32))
        case .ipv6: mask(width: 64, bits: length > 64 ? length - 64 : 0)
        }
    }

    /// The `bits` highest of the `width` lowest bits of a word, set.
    private static func mask(width: UInt8, bits: UInt8) -> UInt64 {
        guard bits > 0 else { return 0 }
        let field: UInt64 = width == 64 ? ~0 : (1 << UInt64(width)) - 1
        return field & ~((1 << UInt64(width - bits)) &- 1)
    }

    private enum CodingKeys: String, CodingKey {
        case prefix
        case length
    }

    /// Decodes a block, refusing a length or a prefix that is not of its form.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            prefix: container.decode(InternetAddress.self, forKey: .prefix),
            length: container.decode(UInt8.self, forKey: .length)
        )
    }

    /// Encodes the block as its first address and its length.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(first, forKey: .prefix)
        try container.encode(length, forKey: .length)
    }
}
