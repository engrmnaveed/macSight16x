// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet

/// A small seeded random number generator (SplitMix64), so any failing input can be made again from its seed.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }

    /// A number below `bound`.
    mutating func below(_ bound: Int) -> Int {
        Int(next() % UInt64(bound))
    }

    /// True `percent` times in a hundred.
    mutating func chance(_ percent: Int) -> Bool {
        below(100) < percent
    }
}

/// Blocks with every option the package reads, made up for tests. Names are invented, addresses come from the
/// documentation ranges (RFC 5737, RFC 3849, RFC 7042), and the enterprise number is the one RFC 5612 sets aside
/// for documentation.
enum Fixture {
    static let documentationEnterprise: UInt32 = 32473

    static func section(_ order: PcapngByteOrder) -> PcapngSection {
        PcapngSection(
            byteOrder: order,
            hardware: ObservedString("Example Hardware 1"),
            operatingSystem: ObservedString("Example OS 1.0"),
            application: ObservedString("Sight test fixture"),
            comments: [ObservedString("first comment"), ObservedString("second, with ünïcödé \u{1F600}")],
            custom: [
                PcapngCustomOption(
                    enterpriseNumber: documentationEnterprise,
                    isCopyable: true,
                    value: .text(ObservedString("custom text"))
                ),
                PcapngCustomOption(
                    enterpriseNumber: documentationEnterprise,
                    isCopyable: false,
                    value: .binary([1, 2, 3])
                ),
            ],
            others: [PcapngOption(code: 0x8001, value: [9, 8, 7, 6, 5])]
        )
    }

    static func interface(resolution: PcapngTimestampResolution? = .nanoseconds) -> PcapngInterface {
        PcapngInterface(
            linkType: .ethernet,
            snapLength: 65535,
            name: ObservedString("example0"),
            interfaceDescription: ObservedString("An example interface"),
            ipv4Addresses: [
                PcapngInterface.IPv4Address(address: .ipv4(192, 0, 2, 10), netmask: .ipv4(255, 255, 255, 0)),
                PcapngInterface.IPv4Address(address: .ipv4(198, 51, 100, 7), netmask: .ipv4(255, 255, 255, 128)),
            ],
            ipv6Addresses: [
                PcapngInterface.IPv6Address(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 1), prefixLength: 64),
            ],
            macAddress: [0x00, 0x00, 0x5E, 0x00, 0x53, 0x01],
            euiAddress: [0x00, 0x00, 0x5E, 0xEF, 0x10, 0x00, 0x00, 0x01],
            timestampResolution: resolution,
            operatingSystem: ObservedString("Example OS 1.0"),
            frameCheckLength: 4,
            timestampOffset: -3600,
            hardware: ObservedString("Example NIC"),
            transmitSpeed: 1_000_000_000,
            receiveSpeed: 100_000_000,
            timeZoneName: ObservedString("Etc/UTC"),
            comments: [ObservedString("interface comment")],
            custom: [PcapngCustomOption(
                enterpriseNumber: documentationEnterprise,
                isCopyable: true,
                value: .binary([0xAA])
            )],
            others: [
                PcapngOption(code: OptionCode.Interface.timeZone, value: [0, 0, 0, 0]),
                PcapngOption(code: OptionCode.Interface.filter, value: [0] + Array("udp".utf8)),
                PcapngOption(code: 0xFFFF, value: []),
            ]
        )
    }

    static func packet(
        interfaceID: UInt32 = 0,
        data: [UInt8] = Array(0 ..< 61),
        timestamp: UInt64 = 1_796_000_000_123_456_789
    ) -> PcapngPacket {
        PcapngPacket(
            interfaceID: interfaceID,
            timestamp: timestamp,
            originalLength: UInt32(data.count) + 100,
            data: data,
            flags: PcapngPacketFlags(rawValue: 0x0100_0006 | 0x2),
            hashes: [
                PcapngPacket.Hash(algorithm: 2, value: [1, 2, 3, 4]),
                PcapngPacket.Hash(algorithm: 9, value: [5, 6, 7]),
            ],
            dropCount: 3,
            packetID: 0x0102_0304_0506_0708,
            queue: 2,
            verdicts: [PcapngPacket.Verdict(type: 2, value: [0, 0, 0, 0, 0, 0, 0, 2])],
            processes: [
                PcapngPacket.ProcessThread(processID: 4242, threadID: 0),
                PcapngPacket.ProcessThread(processID: 1234, threadID: 77),
            ],
            comments: [ObservedString("packet comment")],
            custom: [PcapngCustomOption(
                enterpriseNumber: documentationEnterprise,
                isCopyable: false,
                value: .text(ObservedString("x"))
            )],
            others: [PcapngOption(code: 0x8002, value: [1])]
        )
    }

    /// A packet with no options, the way most packets are written.
    static func plainPacket(interfaceID: UInt32 = 0, data: [UInt8], timestamp: UInt64) -> PcapngPacket {
        PcapngPacket(interfaceID: interfaceID, timestamp: timestamp, originalLength: UInt32(data.count), data: data)
    }

    /// One section of every kind of block: an interface with every option, one with none, packets on both with
    /// every option and with none, of every data length modulo four, and a custom block.
    static func blocks(_ order: PcapngByteOrder) -> [PcapngBlock] {
        [
            .section(section(order)),
            .interface(interface()),
            .interface(PcapngInterface(linkType: .raw)),
            .packet(packet()),
            .packet(plainPacket(interfaceID: 1, data: [0x45], timestamp: 1)),
            .packet(plainPacket(interfaceID: 0, data: [], timestamp: 0)),
            .other(PcapngOtherBlock(blockType: 0x0000_0BAD, body: [0, 0, 0x7E, 0xD9, 1, 2, 3, 4])),
            .packet(plainPacket(interfaceID: 1, data: [1, 2], timestamp: UInt64.max)),
            .packet(plainPacket(interfaceID: 1, data: [1, 2, 3], timestamp: 1 << 32)),
            .packet(plainPacket(interfaceID: 0, data: [1, 2, 3, 4], timestamp: 5)),
        ]
    }

    /// The blocks of `blocks(_:)` as the reader returns them when it was not asked to keep custom blocks.
    static func skipped(_ blocks: [PcapngBlock]) -> [PcapngBlock] {
        blocks.map { block in
            guard case let .other(other) = block, case let .kept(body) = other.content else { return block }
            return .other(PcapngOtherBlock(blockType: other.blockType, content: .skipped(bodyLength: body.count)))
        }
    }
}

/// What reading a whole file gave: the blocks before it stopped, and why it stopped if it did not reach the end.
struct ReadOutcome: Equatable {
    var blocks: [PcapngBlock] = []
    var error: PcapngReadError?
    var offset = 0
}

/// Reads every block of `bytes`, stopping at the first error. Never more than `limit` blocks, so that a reader that
/// failed to move on would end the test rather than hang it.
func readAll(_ bytes: [UInt8], keeping types: Set<UInt32> = [], limit: Int = 100_000) -> ReadOutcome {
    var reader = PcapngReader(bytes: bytes, keepingBodiesOf: types)
    var outcome = ReadOutcome()
    do {
        while outcome.blocks.count < limit, let block = try reader.next() {
            outcome.blocks.append(block)
        }
    } catch {
        outcome.error = error
    }
    outcome.offset = reader.offset
    return outcome
}

/// Builds pcapng bytes by hand, so that a test can write what the writer never would.
enum Raw {
    /// The smallest valid file: a little-endian section header with no options.
    static let header = sectionHeader()
    /// The smallest file with an interface to put packets on.
    static let headerAndInterface = sectionHeader() + interface()

    static func number(_ value: UInt64, width: Int, _ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        var bytes: [UInt8] = []
        order.append(value, width: width, to: &bytes)
        return bytes
    }

    static func u16(_ value: UInt16, _ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        number(UInt64(value), width: 2, order)
    }

    static func u32(_ value: UInt32, _ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        number(UInt64(value), width: 4, order)
    }

    static func u64(_ value: UInt64, _ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        number(value, width: 8, order)
    }

    /// A block of this type and body, its lengths right unless `length` or `trailer` say otherwise.
    static func block(
        _ type: UInt32,
        _ body: [UInt8],
        _ order: PcapngByteOrder = .littleEndian,
        length: UInt32? = nil,
        trailer: UInt32? = nil
    ) -> [UInt8] {
        let right = UInt32(body.count + 12)
        return u32(type, order) + u32(length ?? right, order) + body + u32(trailer ?? length ?? right, order)
    }

    /// An option, its value padded, its length right unless `length` says otherwise.
    static func option(
        _ code: UInt16,
        _ value: [UInt8],
        _ order: PcapngByteOrder = .littleEndian,
        length: UInt16? = nil
    ) -> [UInt8] {
        let padding = [UInt8](repeating: 0, count: (4 - value.count % 4) % 4)
        return u16(code, order) + u16(length ?? UInt16(value.count), order) + value + padding
    }

    static func endOfOptions(_ order: PcapngByteOrder = .littleEndian) -> [UInt8] {
        u16(0, order) + u16(0, order)
    }

    static func sectionHeader(
        _ order: PcapngByteOrder = .littleEndian,
        major: UInt16 = 1,
        minor: UInt16 = 0,
        sectionLength: UInt64 = UInt64.max,
        options: [UInt8] = [],
        magic: UInt32 = 0x1A2B_3C4D,
        length: UInt32? = nil,
        trailer: UInt32? = nil
    ) -> [UInt8] {
        let body = u32(magic, order) + u16(major, order) + u16(minor, order) + u64(sectionLength, order) + options
        return block(BlockType.sectionHeader, body, order, length: length, trailer: trailer)
    }

    static func interface(
        _ order: PcapngByteOrder = .littleEndian,
        linkType: UInt16 = 1,
        reserved: UInt16 = 0,
        snapLength: UInt32 = 0,
        options: [UInt8] = [],
        length: UInt32? = nil,
        trailer: UInt32? = nil
    ) -> [UInt8] {
        let body = u16(linkType, order) + u16(reserved, order) + u32(snapLength, order) + options
        return block(BlockType.interfaceDescription, body, order, length: length, trailer: trailer)
    }

    static func packet(
        _ order: PcapngByteOrder = .littleEndian,
        interface: UInt32 = 0,
        timestamp: UInt64 = 0,
        data: [UInt8] = [],
        capturedLength: UInt32? = nil,
        originalLength: UInt32? = nil,
        options: [UInt8] = [],
        length: UInt32? = nil,
        trailer: UInt32? = nil
    ) -> [UInt8] {
        let padding = [UInt8](repeating: 0, count: (4 - data.count % 4) % 4)
        let body = u32(interface, order) + u32(UInt32(truncatingIfNeeded: timestamp >> 32), order)
            + u32(UInt32(truncatingIfNeeded: timestamp), order) + u32(capturedLength ?? UInt32(data.count), order)
            + u32(originalLength ?? UInt32(data.count), order) + data + padding + options
        return block(BlockType.enhancedPacket, body, order, length: length, trailer: trailer)
    }
}
