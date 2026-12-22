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

    /// Text for a new file. Fixtures hold no zero character and nothing over the limit.
    static func text(_ string: String) -> PcapngText {
        try! PcapngText(ObservedString(string))
    }

    static func section(_ order: PcapngByteOrder) -> PcapngSection {
        PcapngSection(
            byteOrder: order,
            hardware: text("Example Hardware 1"),
            operatingSystem: text("Example OS 1.0"),
            application: text("Sight test fixture"),
            comments: [text("first comment"), text("second, with ünïcödé \u{1F600}")],
            custom: [
                PcapngCustomOption(
                    enterpriseNumber: documentationEnterprise,
                    isCopyable: true,
                    value: .text(text("custom text"))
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
            name: text("example0"),
            interfaceDescription: text("An example interface"),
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
            operatingSystem: text("Example OS 1.0"),
            frameCheckLength: 4,
            timestampOffset: -3600,
            hardware: text("Example NIC"),
            transmitSpeed: 1_000_000_000,
            receiveSpeed: 100_000_000,
            timeZoneName: text("Etc/UTC"),
            comments: [text("interface comment")],
            custom: [PcapngCustomOption(
                enterpriseNumber: documentationEnterprise,
                isCopyable: true,
                value: .binary([0xAA])
            )],
            others: [
                PcapngOption(code: OptionCode.Interface.timeZone, value: [0, 0, 0, 0]),
                PcapngOption(code: OptionCode.Interface.filter, value: PcapngBytes([0] + Array("udp".utf8))),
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
            data: PcapngBytes(data),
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
            comments: [text("packet comment")],
            custom: [PcapngCustomOption(
                enterpriseNumber: documentationEnterprise,
                isCopyable: false,
                value: .text(text("x"))
            )],
            others: [PcapngOption(code: 0x8002, value: [1])]
        )
    }

    /// A packet with no options, the way most packets are written.
    static func plainPacket(interfaceID: UInt32 = 0, data: [UInt8], timestamp: UInt64) -> PcapngPacket {
        PcapngPacket(
            interfaceID: interfaceID,
            timestamp: timestamp,
            originalLength: UInt32(data.count),
            data: PcapngBytes(data)
        )
    }

    /// A packet with no time, as a simple packet block holds it.
    static func simplePacket(_ data: [UInt8]) -> PcapngPacket {
        PcapngPacket(interfaceID: 0, timestamp: nil, originalLength: UInt32(data.count), data: PcapngBytes(data))
    }

    /// One section of every kind of block: an interface with every option, one with none, packets on both with
    /// every option and with none, of every data length modulo four, packets with no time, and a custom block of each
    /// kind.
    static func blocks(_ order: PcapngByteOrder) -> [PcapngBlock] {
        [
            .section(section(order)),
            .interface(interface()),
            .interface(PcapngInterface(linkType: .raw)),
            .packet(packet()),
            .packet(plainPacket(interfaceID: 1, data: [0x45], timestamp: 1)),
            .packet(plainPacket(interfaceID: 0, data: [], timestamp: 0)),
            .other(PcapngOtherBlock(blockType: BlockType.customCopyable, body: [0, 0, 0x7E, 0xD9, 1, 2, 3, 4])),
            .packet(plainPacket(interfaceID: 1, data: [1, 2], timestamp: UInt64.max)),
            .other(PcapngOtherBlock(blockType: BlockType.customNotCopyable, body: [0, 0, 0x7E, 0xD9])),
            .packet(simplePacket([1, 2, 3, 4, 5])),
            .packet(simplePacket([])),
            .packet(plainPacket(interfaceID: 1, data: [1, 2, 3], timestamp: 1 << 32)),
            .packet(plainPacket(interfaceID: 0, data: [1, 2, 3, 4], timestamp: 5)),
        ]
    }

    /// The types of other block the tests ask the reader to keep.
    static let keptTypes: Set<UInt32> = [BlockType.customCopyable, BlockType.customNotCopyable]

    /// Written blocks as the reader returns them: custom values that say not to copy them are marked to be left out
    /// of rewrites, and other blocks of types not in `kept` are skipped.
    static func asRead(_ blocks: [PcapngBlock], keeping kept: Set<UInt32> = keptTypes) -> [PcapngBlock] {
        blocks.map { block in
            switch block {
            case var .section(section):
                section.custom = section.custom.map(asRead)
                return .section(section)
            case var .interface(interface):
                interface.custom = interface.custom.map(asRead)
                return .interface(interface)
            case var .packet(packet):
                packet.custom = packet.custom.map(asRead)
                return .packet(packet)
            case let .other(other):
                guard case let .kept(body) = other.content else { return block }
                guard kept.contains(other.blockType) else {
                    return .other(PcapngOtherBlock(
                        blockType: other.blockType,
                        content: .skipped(bodyLength: body.count)
                    ))
                }
                return .other(PcapngOtherBlock(blockType: other.blockType, content: other.content, fromFile: true))
            }
        }
    }

    /// A custom option as the reader returns it.
    static func asRead(_ option: PcapngCustomOption) -> PcapngCustomOption {
        PcapngCustomOption(
            enterpriseNumber: option.enterpriseNumber,
            isCopyable: option.isCopyable,
            value: option.value,
            fromFile: true
        )
    }

    /// Blocks as a rewrite leaves them: without what was read from a file and says not to copy it, and without the
    /// skipped blocks, which have no body to write.
    static func rewritable(_ blocks: [PcapngBlock]) -> [PcapngBlock] {
        blocks.compactMap { block in
            switch block {
            case var .section(section):
                section.custom.removeAll(where: \.isLeftOutOfRewrites)
                return .section(section)
            case var .interface(interface):
                interface.custom.removeAll(where: \.isLeftOutOfRewrites)
                return .interface(interface)
            case var .packet(packet):
                packet.custom.removeAll(where: \.isLeftOutOfRewrites)
                packet.others.removeAll(where: \.isLeftOutOfRewrites)
                return .packet(packet)
            case let .other(other):
                guard case .kept = other.content, !other.isLeftOutOfRewrites else { return nil }
                return block
            }
        }
    }
}

/// What reading a whole file gave: the blocks before it stopped, and why it stopped if it did not reach the end.
struct ReadOutcome: Equatable {
    var blocks: [PcapngBlock] = []
    var error: PcapngReadError?
    var offset = 0
    var report = PcapngReadReport()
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
    outcome.report = reader.report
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

    static func simplePacket(
        _ order: PcapngByteOrder = .littleEndian,
        data: [UInt8] = [],
        originalLength: UInt32? = nil
    ) -> [UInt8] {
        let padding = [UInt8](repeating: 0, count: (4 - data.count % 4) % 4)
        return block(
            BlockType.simplePacket,
            u32(originalLength ?? UInt32(data.count), order) + data + padding,
            order
        )
    }

    /// An obsolete packet block, whose drops are not known unless `drops` says how many. The rest is laid out as an
    /// enhanced packet's is.
    static func obsoletePacket(
        _ order: PcapngByteOrder = .littleEndian,
        interface: UInt16 = 0,
        drops: UInt16 = .max,
        timestamp: UInt64 = 0,
        data: [UInt8] = [],
        capturedLength: UInt32? = nil,
        originalLength: UInt32? = nil,
        options: [UInt8] = [],
        length: UInt32? = nil
    ) -> [UInt8] {
        let enhanced = packet(
            order,
            timestamp: timestamp,
            data: data,
            capturedLength: capturedLength,
            originalLength: originalLength,
            options: options
        )
        let body = u16(interface, order) + u16(drops, order) + enhanced[12 ..< enhanced.count - 4]
        return block(BlockType.obsoletePacket, body, order, length: length)
    }
}
