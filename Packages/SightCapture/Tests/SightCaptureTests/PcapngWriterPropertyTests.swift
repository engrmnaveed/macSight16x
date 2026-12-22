// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightNet
import Testing

/// Random blocks a caller might build, near every edge the writer checks, from a seed.
struct BlockMaker {
    var random: SeededGenerator

    /// The other block types the maker uses that the reader may keep.
    static let keptTypes: Set<UInt32> = [BlockType.customCopyable, BlockType.customNotCopyable, 0x8000_0001]

    /// Up to `most` bytes: random ones when few, one repeated byte when many, so that large values cost little.
    mutating func bytes(upTo most: Int) -> PcapngBytes {
        let count = random.chance(3) ? most : random.below(most + 1)
        guard count <= 64 else { return PcapngBytes([UInt8](
            repeating: UInt8(truncatingIfNeeded: random.next()),
            count: count
        )) }
        return PcapngBytes((0 ..< count).map { _ in UInt8(truncatingIfNeeded: random.next()) })
    }

    /// Exactly `count` bytes most of the time, and now and then a byte fewer or more.
    mutating func bytes(near count: Int) -> PcapngBytes {
        bytes(upTo: 0).isEmpty && random.chance(85) ? bytes(exactly: count) : bytes(exactly: max(
            count + random.below(3) - 1,
            0
        ))
    }

    mutating func bytes(exactly count: Int) -> PcapngBytes {
        PcapngBytes((0 ..< count).map { _ in UInt8(truncatingIfNeeded: random.next()) })
    }

    mutating func text() -> PcapngText? {
        guard random.chance(60) else { return nil }
        let most = random.chance(2) ? 70000 : random.chance(20) ? 4100 : 40
        return PcapngText(bytes: bytes(upTo: most))
    }

    mutating func common() -> CommonOptions {
        var options = CommonOptions()
        for _ in 0 ..< random.below(3) {
            if let text = text() {
                options.comments.append(text)
            }
        }
        for _ in 0 ..< random.below(3) {
            let value: PcapngCustomOption.Value = random
                .chance(50) ? .text(text() ?? PcapngText(bytes: [])) : .binary(bytes(upTo: 20))
            options.custom.append(PcapngCustomOption(
                enterpriseNumber: UInt32(random.below(70000)),
                isCopyable: random.chance(50),
                value: value
            ))
        }
        // Mostly codes no block reads into a field; now and then one the writer must refuse in `others`.
        let codes: [UInt16] = [10, 11, 19, 99, 0x8000, 0xFFFF]
        let refusedCodes: [UInt16] = [0, 1, 2, 9, 2988]
        for _ in 0 ..< random.below(3) {
            let code = random
                .chance(8) ? refusedCodes[random.below(refusedCodes.count)] : codes[random.below(codes.count)]
            options.others.append(PcapngOption(code: code, value: bytes(upTo: random.chance(1) ? 70000 : 9)))
        }
        if random.chance(1) {
            options.comments += Array(repeating: PcapngText(bytes: [0x61]), count: PcapngLimits.optionsPerBlock)
        }
        return options
    }

    mutating func section() -> PcapngSection {
        let common = common()
        return PcapngSection(
            byteOrder: random.chance(50) ? .littleEndian : .bigEndian,
            hardware: text(),
            operatingSystem: text(),
            application: text(),
            comments: common.comments,
            custom: common.custom,
            others: common.others
        )
    }

    mutating func address(family six: Bool) -> InternetAddress {
        six ? .ipv6(high: random.next(), low: random.next()) : .ipv4(1, 2, 3, UInt8(truncatingIfNeeded: random.next()))
    }

    mutating func number<Value: FixedWidthInteger>(_: Value.Type) -> Value? {
        random.chance(40) ? Value(truncatingIfNeeded: random.next()) : nil
    }

    mutating func interface() -> PcapngInterface {
        var interface = PcapngInterface(linkType: PcapngLinkType(rawValue: UInt16(random.below(300))))
        interface.snapLength = UInt32(random.below(3000))
        interface.name = text()
        interface.interfaceDescription = text()
        for _ in 0 ..< random.below(3) {
            interface.ipv4Addresses.append(.init(
                address: address(family: random.chance(5)),
                netmask: address(family: false)
            ))
            interface.ipv6Addresses.append(.init(
                address: address(family: !random.chance(5)),
                prefixLength: UInt8(random.below(256))
            ))
        }
        interface.macAddress = random.chance(30) ? bytes(near: 6) : nil
        interface.euiAddress = random.chance(30) ? bytes(near: 8) : nil
        interface.speed = number(UInt64.self)
        interface.transmitSpeed = number(UInt64.self)
        interface.receiveSpeed = number(UInt64.self)
        interface.timestampResolution = number(UInt8.self).map(PcapngTimestampResolution.init)
        interface.frameCheckLength = number(UInt8.self)
        interface.timestampOffset = number(Int64.self)
        interface.operatingSystem = text()
        interface.hardware = text()
        interface.timeZoneName = text()
        let common = common()
        interface.comments = common.comments
        interface.custom = common.custom
        interface.others = common.others
        return interface
    }

    mutating func packet(interfaces: Int) -> PcapngPacket {
        let data = random.chance(2) ? bytes(upTo: PcapngLimits.blockBytes + 10) : bytes(upTo: 300)
        let interface = interfaces > 0 && random.chance(90) ? random.below(interfaces) : random.below(interfaces + 2)
        var packet = PcapngPacket(
            interfaceID: UInt32(interface),
            timestamp: random.next(),
            originalLength: UInt32(truncatingIfNeeded: random.next()),
            data: data
        )
        packet.flags = number(UInt32.self).map(PcapngPacketFlags.init)
        for _ in 0 ..< random.below(3) {
            let algorithm = UInt8(random.below(8))
            packet.hashes.append(.init(
                algorithm: algorithm,
                value: bytes(near: PcapngPacket.Hash.length(of: algorithm) ?? 3)
            ))
            let type = UInt8(random.below(4))
            packet.verdicts.append(.init(type: type, value: bytes(near: PcapngPacket.Verdict.length(of: type) ?? 2)))
            packet.processes.append(.init(processID: UInt32(truncatingIfNeeded: random.next()), threadID: 0))
        }
        packet.dropCount = number(UInt64.self)
        packet.packetID = number(UInt64.self)
        packet.queue = number(UInt32.self)
        let common = common()
        packet.comments = common.comments
        packet.custom = common.custom
        packet.others = common.others
        return packet
    }

    /// A packet with no time, mostly one that a simple packet block can hold on a first interface of this snapshot
    /// length: no options, and as many bytes as the interface keeps.
    mutating func simplePacket(snapLength: UInt32) -> PcapngPacket {
        let original = UInt32(random.below(400))
        let kept = Int(snapLength == 0 ? original : min(original, snapLength))
        var packet = PcapngPacket(
            interfaceID: random.chance(95) ? 0 : 1,
            timestamp: nil,
            originalLength: original,
            data: random.chance(90) ? bytes(exactly: kept) : bytes(near: kept)
        )
        if random.chance(5) {
            packet.dropCount = 0
        }
        return packet
    }

    mutating func other() -> PcapngOtherBlock {
        let types: [UInt32] = [
            BlockType.customCopyable,
            BlockType.customNotCopyable,
            0x8000_0001,
            BlockType.interfaceStatistics,
        ]
        let refusedTypes: [UInt32] = [0, 1, 2, 3, 6, 10, 0x0A0D_0A42]
        let type = random.chance(15) ? refusedTypes[random.below(refusedTypes.count)] : types[random.below(types.count)]
        guard !random.chance(5) else { return PcapngOtherBlock(blockType: type, content: .skipped(bodyLength: 4)) }
        let count = random.chance(90) ? 4 * random.below(5) : 1 + random.below(15)
        return PcapngOtherBlock(blockType: type, body: bytes(exactly: count))
    }
}

extension BlockMaker {
    /// The next block of a file: a section first, then mostly an interface, then any kind. The section has this many
    /// interfaces, and the first of them this snapshot length.
    mutating func block(at index: Int, interfaces: Int, snapLength: UInt32) -> PcapngBlock {
        let kind = index == 0 ? 0 : interfaces == 0 && random.chance(80) ? 1 : random.below(11)
        return switch kind {
        case 0: .section(section())
        case 1, 2: .interface(interface())
        case 3, 4, 5, 6: .packet(packet(interfaces: interfaces))
        case 7: .packet(simplePacket(snapLength: snapLength))
        default: .other(other())
        }
    }
}

/// A caller cannot make the writer write a file its own reader refuses or reads back differently.
struct PcapngWriterPropertyTests {
    @Test func `whatever a caller builds, the writer refuses it or its reader reads it back the same`() {
        var problems: [String] = []
        var written = 0
        var refused = 0
        var reasons: [String: Int] = [:]
        for seed in UInt64(0) ..< 1500 {
            var maker = BlockMaker(random: SeededGenerator(state: seed))
            var writer = PcapngWriter()
            var output: [UInt8] = []
            var accepted: [PcapngBlock] = []
            var interfaces = 0
            var snapLength: UInt32 = 0
            for index in 0 ..< 2 + maker.random.below(12) {
                let block = maker.block(at: index, interfaces: interfaces, snapLength: snapLength)
                do {
                    try writer.write(block, into: &output)
                    accepted.append(block)
                    written += 1
                    if case .section = block {
                        interfaces = 0
                    } else if case let .interface(interface) = block {
                        snapLength = interfaces == 0 ? interface.snapLength : snapLength
                        interfaces += 1
                    }
                } catch {
                    refused += 1
                    reasons["\(error)", default: 0] += 1
                }
            }
            let expected = Fixture.asRead(accepted.filter(Self.isWritten), keeping: BlockMaker.keptTypes)
            let read = readAll(output, keeping: BlockMaker.keptTypes)
            if output.isEmpty ? !expected.isEmpty : (read.error != nil || read.blocks != expected) {
                problems.append("seed \(seed): \(read.error.map { "\($0)" } ?? "read back differently")")
            }
        }
        print("Writer property: \(written) blocks written, \(refused) refused: \(reasons.sorted { $0.key < $1.key })")

        #expect(problems.isEmpty, "\(problems.prefix(5))")
        // Most blocks are written and compared, and every kind of refusal is met now and then.
        #expect(written > 2 * refused && refused > 500)
        #expect(reasons["notSimplePacket", default: 0] > 0)
    }

    /// Whether the writer writes anything for an accepted block: not for an other block read as not to be copied.
    static func isWritten(_ block: PcapngBlock) -> Bool {
        guard case let .other(other) = block else { return true }
        return !other.isLeftOutOfRewrites
    }
}
