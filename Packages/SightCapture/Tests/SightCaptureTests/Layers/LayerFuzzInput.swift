// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture

/// A made-up packet for the seeded tests: a tenth are random bytes, and the rest valid packets of random shape, most
/// of them then changed in a few places.
struct LayerFuzzInput {
    /// Where an input came from.
    enum Origin: String, CaseIterable {
        case random
        case valid
        case changed
    }

    var bytes: [UInt8]
    var linkType: PcapngLinkType
    /// How many more bytes the packet had on the wire.
    var missing = 0
    var origin = Origin.random

    static func make(using random: inout SeededGenerator) -> LayerFuzzInput {
        if random.chance(10) {
            let types: [PcapngLinkType] = [.ethernet, .raw, .ipv4, .ipv6]
            return LayerFuzzInput(bytes: noise(random.below(200), &random), linkType: types[random.below(4)])
        }
        var input = switch random.below(4) {
        case 0: LayerFuzzInput(bytes: ipv4(depth: 0, &random), linkType: .ipv4)
        case 1: LayerFuzzInput(bytes: ipv6(depth: 0, &random), linkType: .ipv6)
        default: LayerFuzzInput(bytes: frame(&random), linkType: .ethernet)
        }
        let changes = random.below(5)
        for _ in 0 ..< changes {
            change(&input.bytes, &random)
        }
        if random.chance(20) {
            // The capture kept only the start of the packet.
            input.missing = random.below(input.bytes.count + 1)
            input.bytes.removeLast(input.missing)
        }
        input.origin = changes > 0 ? .changed : .valid
        return input
    }

    // MARK: Valid packets

    static func noise(_ count: Int, _ random: inout SeededGenerator) -> [UInt8] {
        (0 ..< count).map { _ in UInt8(truncatingIfNeeded: random.next()) }
    }

    private static func frame(_ random: inout SeededGenerator) -> [UInt8] {
        let tags = (0 ..< (random.chance(20) ? random.below(4) : 0)).map { _ in
            hex(random.chance(50) ? "8100" : "88a8") + noise(2, &random)
        }
        let padding = [UInt8](repeating: 0, count: random.chance(30) ? random.below(20) : 0)
        switch random.below(10) {
        case 0: return Packet.ethernet(0x0806, Packet.arp() + padding, tags: tags)
        case 1:
            let body = noise(random.below(60), &random)
            let isNeither = random.chance(20)
            return Packet.ethernet(isNeither ? 1501 + random.below(35) : body.count, body + padding, tags: tags)
        case 2 ... 5: return Packet.ethernet(0x0800, ipv4(depth: 0, &random) + padding, tags: tags)
        default: return Packet.ethernet(0x86DD, ipv6(depth: 0, &random) + padding, tags: tags)
        }
    }

    private static func ipv4(depth: Int, _ random: inout SeededGenerator) -> [UInt8] {
        var options: [UInt8] = []
        if random.chance(25) {
            while options.count < 30, random.chance(70) {
                let data = noise(random.below(6), &random)
                options += random.chance(30) ? [1] : [UInt8(7 + random.below(200)), UInt8(data.count + 2)] + data
            }
            options += [UInt8](repeating: 0, count: (4 - options.count % 4) % 4)
        }
        let fragment = random.chance(10) ? [0x2000, 0x2001, 0x0001, 0x4000][random.below(4)] : 0
        let (number, payload) = carried(depth: depth, isIPv6: false, &random)
        return Packet.ipv4(number, payload, options: options, fragment: fragment)
    }

    private static func ipv6(depth: Int, _ random: inout SeededGenerator) -> [UInt8] {
        if depth == 0, random.chance(1) {
            // A jumbo payload, half of them with a Fragment header, which it may not have.
            let datagram = Packet.udp([UInt8](repeating: 1, count: 65528 + random.below(2000)), length: 0)
            let isFragment = random.chance(50)
            let fragment = isFragment ? Packet.fragmentHeader(next: 17, offset: 0, hasMore: random.chance(50)) : []
            return JumboPayloadTests.jumbo(isFragment ? 44 : 17, fragment + datagram)
        }
        var (next, payload) = carried(depth: depth, isIPv6: true, &random)
        let headers = random.chance(35) ? random.below(random.chance(10) ? 20 : 4) : 0
        for index in 0 ..< headers {
            // Hop-by-hop options belong first, and a few are put elsewhere.
            let isFirst = index == headers - 1 || random.chance(5)
            switch random.below(isFirst ? 5 : 4) {
            case 0:
                payload = [next, 0] + hex("04 00 00000000") + payload
                next = 43
            case 1:
                let offset = random.chance(20) ? 1 : 0
                payload = Packet.fragmentHeader(next: next, offset: offset, hasMore: random.chance(30)) + payload
                next = 44
            case 2:
                payload = [next, 2, 0, 0] + noise(12, &random) + payload
                next = 51
            case 3:
                payload = Packet.optionsHeader(next: next, headerOptions(&random)) + payload
                next = 60
            default:
                payload = Packet.optionsHeader(next: next, headerOptions(&random)) + payload
                next = 0
            }
        }
        if random.chance(2) {
            // Too short for one.
            return JumboPayloadTests.jumbo(next, payload)
        }
        return Packet.ipv6(next, payload)
    }

    private static func headerOptions(_ random: inout SeededGenerator) -> [UInt8] {
        let most = random.chance(3) ? 300 : 4
        return (0 ..< random.below(most)).flatMap { _ -> [UInt8] in
            let data = noise(random.below(3), &random)
            return random.chance(50) ? [0] : [UInt8(1 + random.below(60)), UInt8(data.count)] + data
        }
    }

    /// A protocol number and a payload of that protocol.
    private static func carried(depth: Int, isIPv6: Bool, _ random: inout SeededGenerator) -> (UInt8, [UInt8]) {
        let data = noise(random.below(random.below(1000) == 0 ? 70000 : 40), &random)
        // A few packets are nested past the limit; most not at all.
        let nests = depth == 0 ? random.chance(12) : depth < 18 && random.chance(depth > 2 ? 95 : 50)
        if nests {
            return random.chance(50) ? (4, ipv4(depth: depth + 1, &random)) : (41, ipv6(depth: depth + 1, &random))
        }
        switch random.below(10) {
        case 0, 1: return (6, Packet.tcp(data, options: segmentOptions(&random)))
        case 2, 3: return (6, Packet.tcp(http(&random), options: segmentOptions(&random)))
        case 4: return (17, Packet.udp(dhcp(&random), to: 67 + random.below(2)))
        case 5, 6: return (17, Packet.udp(data, length: random.chance(5) ? 0 : nil))
        case 7: return (random.chance(50) ? 50 : 59, data)
        default: return isIPv6 ? (58, icmpv6(depth: depth, data, &random)) : (1, icmp(depth: depth, data, &random))
        }
    }

    private static func segmentOptions(_ random: inout SeededGenerator) -> [UInt8] {
        let choices = [
            "020405b4", "01010402", "01030307", "0101080a0000000100000002", "0101050a0000000100000002", "fd04abcd",
            "00000000",
        ]
        return (0 ..< random.below(4)).flatMap { _ in hex(choices[random.below(choices.count)]) }
    }

    private static func icmp(depth: Int, _ data: [UInt8], _ random: inout SeededGenerator) -> [UInt8] {
        let type = [0, 3, 4, 5, 8, 11, 12, 13, 14, 42][random.below(10)]
        switch type {
        case 3, 4, 5, 11, 12:
            let whole = depth < 3 ? ipv4(depth: depth + 1, &random) : data
            let quoted = Array(whole.prefix(random.chance(50) ? 28 : 128))
            let words = random.chance(30) ? quoted.count / 4 : 0
            return Packet.icmp(UInt8(type), UInt8(random.below(5)), [0, UInt8(words), 0, 0] + quoted)
        case 13, 14: return Packet.icmp(UInt8(type), 0, noise(16, &random))
        default: return Packet.icmp(UInt8(type), 0, hex("00010002") + data)
        }
    }

    private static func icmpv6(depth: Int, _ data: [UInt8], _ random: inout SeededGenerator) -> [UInt8] {
        let type = [1, 2, 3, 4, 128, 129, 133, 134, 135, 136, 137, 143][random.below(12)]
        let options = (0 ..< random.below(4)).flatMap { _ -> [UInt8] in
            hex([
                "0101 00005e005301", "0201 00005e005302", "0501 0000 000005dc", "0402 0000 00000000 0000000000000000",
                "0304 40 c0 00278d00 00093a80 00000000 20010db8 00000001 00000000 00000000",
            ][random.below(5)])
        }
        switch type {
        case 1 ... 4:
            let quoted = depth < 3 ? ipv6(depth: depth + 1, &random) : data
            return Packet.icmp(UInt8(type), 0, hex("00000000") + quoted.prefix(1240))
        case 133: return Packet.icmp(133, 0, hex("00000000") + options)
        case 134: return Packet.icmp(134, 0, noise(12, &random) + options)
        case 135, 136: return Packet.icmp(UInt8(type), 0, noise(4, &random) + Packet.source6 + options)
        case 137: return Packet.icmp(137, 0, noise(4, &random) + Packet.source6 + Packet.destination6 + options)
        default: return Packet.icmp(UInt8(type), 0, hex("00010002") + data)
        }
    }

    // MARK: Changes

    /// Changes a packet in one place. Most places are near its start, where the headers are. Few changes make it longer
    /// or shorter: the outermost length is then wrong, and nothing inside is read.
    static func change(_ bytes: inout [UInt8], _ random: inout SeededGenerator) {
        guard bytes.count > 2 else { return }
        let place = random.below(random.chance(75) ? min(bytes.count - 1, 120) : bytes.count - 1)
        switch random.chance(5) ? 4 + random.below(2) : random.below(4) {
        case 0: bytes[place] = UInt8(truncatingIfNeeded: random.next())
        case 1: bytes[place] ^= 1 << UInt8(random.below(8))
        case 2:
            let values = [0, 1, 7, 8, 19, 20, 39, 40, 1500, 1501, 1535, 1536, 65535, bytes.count, bytes.count + 1]
            bytes.replaceSubrange(place ..< place + 2, with: Packet.u16(values[random.below(values.count)]))
        case 3:
            let values: [UInt8] = [0, 1, 4, 6, 17, 41, 43, 44, 50, 51, 58, 59, 60, 0xC2, 0xFF]
            bytes[place] = values[random.below(values.count)]
        case 4: bytes.removeSubrange(place...)
        default: bytes.insert(contentsOf: noise(1 + random.below(4), &random), at: place)
        }
    }
}
