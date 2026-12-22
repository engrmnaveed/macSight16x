// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// Made-up messages of the protocols that TCP and UDP carry, for the seeded tests. A message is changed before it is
/// put in its packet, so the packet's lengths stay right and the change is read.
extension LayerFuzzInput {
    // MARK: DHCP

    /// The options that have a layout, in an order that is the same in every run.
    private static let dhcpCodes = DHCPOptionLayout.all.keys.sorted()

    /// A DHCP message of random options, some of them in its name fields.
    static func dhcp(_ random: inout SeededGenerator) -> [UInt8] {
        let overload = random.chance(30) ? 1 + random.below(3) : 0
        var options = overload > 0 ? Packet.option(52, [UInt8(overload)]) : []
        options += dhcpOptions(random.chance(3) ? 300 : random.below(8), &random)
        if random.chance(80) {
            options += [255] + [UInt8](repeating: 0, count: random.below(8))
        }
        if random.chance(25) {
            change(&options, &random)
        }
        var message = Packet.dhcp(
            options,
            operation: UInt8(1 + random.below(2)),
            hardware: random.chance(80) ? (1, 6) : (UInt8(random.below(33)), UInt8(random.below(20))),
            flags: random.below(65536),
            serverName: dhcpName(64, holdsOptions: overload & 2 != 0, &random),
            bootFile: dhcpName(128, holdsOptions: overload & 1 != 0, &random),
            cookie: random.chance(95) ? Packet.cookie : noise(4, &random)
        )
        if random.chance(10) {
            message.removeLast(random.below(message.count))
        }
        return message
    }

    /// What a name field has: options, a name, or nothing.
    private static func dhcpName(_ size: Int, holdsOptions: Bool, _ random: inout SeededGenerator) -> [UInt8] {
        if holdsOptions {
            return Array((dhcpOptions(random.below(6), &random) + [255]).prefix(size))
        }
        return random.chance(50) ? [] : noise(random.below(size + 1), &random)
    }

    private static func dhcpOptions(_ count: Int, _ random: inout SeededGenerator) -> [UInt8] {
        (0 ..< count).flatMap { _ -> [UInt8] in
            if random.chance(10) {
                return [UInt8](repeating: 0, count: 1 + random.below(4))
            }
            // One in twenty has no layout here, and one in fifty a length that may be wrong.
            let code = random.chance(95) ? dhcpCodes[random.below(dhcpCodes.count)] : UInt8(1 + random.below(254))
            let lengths = (0 ... 24).filter { random.chance(2) || DHCPOptionLayout.all[code]?.takes($0) ?? true }
            let length = lengths.isEmpty ? 0 : lengths[random.below(lengths.count)]
            return Packet.option(code, noise(length, &random))
        }
    }
}
