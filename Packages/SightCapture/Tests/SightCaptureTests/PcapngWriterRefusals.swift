// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// A block the writer must refuse, after the blocks that set it up.
struct Refusal: CustomTestStringConvertible, Sendable {
    let name: String
    let before: [PcapngBlock]
    let block: PcapngBlock
    let error: PcapngWriteError

    init(_ name: String, before: [PcapngBlock] = Refusal.ready, _ block: PcapngBlock, _ error: PcapngWriteError) {
        self.name = name
        self.before = before
        self.block = block
        self.error = error
    }

    var testDescription: String {
        name
    }

    /// A section with one Ethernet interface that keeps at most 100 bytes of a packet.
    static let ready: [PcapngBlock] = [
        .section(PcapngSection(byteOrder: .littleEndian)),
        .interface(PcapngInterface(linkType: .ethernet, snapLength: 100)),
    ]
}

extension Refusal {
    /// Every block the writer refuses, one for each rule. Each is a block its own reader would refuse, or read back as
    /// something else.
    static let all: [Refusal] = {
        func plain(_ data: [UInt8]) -> PcapngBlock {
            .packet(PcapngPacket(
                interfaceID: 0,
                timestamp: 0,
                originalLength: UInt32(data.count),
                data: PcapngBytes(data)
            ))
        }
        let largest = [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 31)
        let unlimited: [PcapngBlock] = [
            .section(PcapngSection(byteOrder: .littleEndian)),
            .interface(PcapngInterface(linkType: .raw)),
        ]
        func interface(_ change: (inout PcapngInterface) -> Void) -> PcapngBlock {
            var interface = PcapngInterface(linkType: .ethernet)
            change(&interface)
            return .interface(interface)
        }
        func packet(_ change: (inout PcapngPacket) -> Void) -> PcapngBlock {
            var packet = PcapngPacket(interfaceID: 0, timestamp: 0, originalLength: 10, data: [1])
            change(&packet)
            return .packet(packet)
        }
        func zeros(_ count: Int) -> PcapngBytes {
            PcapngBytes([UInt8](repeating: 0, count: count))
        }
        let four = InternetAddress.ipv4(192, 0, 2, 1)
        let six = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 1)
        let overflowing = PcapngPacket(
            interfaceID: 0,
            timestamp: 0,
            originalLength: 1_048_000,
            data: PcapngBytes([UInt8](repeating: 1, count: 1_048_000)),
            others: [PcapngOption(code: 0x8000, value: zeros(1000))]
        )
        return [
            Refusal("an interface first", before: [], .interface(PcapngInterface(linkType: .raw)), .noSection),
            Refusal("a packet first", before: [], plain([]), .noSection),
            Refusal(
                "an other block first",
                before: [],
                .other(PcapngOtherBlock(blockType: 0xBAD, body: [])),
                .noSection
            ),
            Refusal("a packet over the limit", before: unlimited, plain(largest), .blockTooLarge),
            Refusal(
                "a packet whose options take it over the limit",
                before: unlimited,
                .packet(overflowing),
                .blockTooLarge
            ),
            Refusal("a packet on interface 1 of 1", plain([]).withInterface(1), .unknownInterface),
            Refusal(
                "an option of 65,536 bytes",
                packet { $0.others = [PcapngOption(code: 0x8000, value: zeros(65536))] },
                .optionTooLong
            ),
            Refusal(
                "custom data of 65,532 bytes",
                packet { $0.custom = [PcapngCustomOption(
                    enterpriseNumber: 1,
                    isCopyable: true,
                    value: .binary(zeros(65532))
                )] },
                .optionTooLong
            ),
            Refusal(
                "513 comments",
                packet { $0.comments = Array(repeating: Fixture.text("c"), count: PcapngLimits.optionsPerBlock + 1) },
                .tooManyOptions
            ),
            Refusal(
                "an end marker in others",
                packet { $0.others = [PcapngOption(code: 0, value: [])] },
                .reservedOptionCode
            ),
            Refusal(
                "a comment in others",
                packet { $0.others = [PcapngOption(code: 1, value: [0x61])] },
                .reservedOptionCode
            ),
            Refusal(
                "a custom code in others",
                packet { $0.others = [PcapngOption(code: 19373, value: [0, 0, 0, 0])] },
                .reservedOptionCode
            ),
            Refusal(
                "epb_flags in others",
                packet { $0.others = [PcapngOption(code: 2, value: zeros(4))] },
                .reservedOptionCode
            ),
            Refusal(
                "if_tsresol in others",
                interface { $0.others = [PcapngOption(code: 9, value: [6])] },
                .reservedOptionCode
            ),
            Refusal(
                "shb_os in others",
                before: [],
                .section(PcapngSection(byteOrder: .bigEndian, others: [PcapngOption(code: 3, value: [0x61])])),
                .reservedOptionCode
            ),
            Refusal(
                "two if_filter",
                interface { $0.others = [PcapngOption(code: 11, value: [0]), PcapngOption(code: 11, value: [0])] },
                .repeatedOption
            ),
            Refusal(
                "an IPv6 address as IPv4",
                interface { $0.ipv4Addresses = [.init(address: six, netmask: four)] },
                .badOptionValue
            ),
            Refusal(
                "an IPv6 netmask as IPv4",
                interface { $0.ipv4Addresses = [.init(address: four, netmask: six)] },
                .badOptionValue
            ),
            Refusal(
                "an IPv4 address as IPv6",
                interface { $0.ipv6Addresses = [.init(address: four, prefixLength: 24)] },
                .badOptionValue
            ),
            Refusal("a MAC address of 5 bytes", interface { $0.macAddress = [0, 0, 0x5E, 0, 0x53] }, .badOptionValue),
            Refusal(
                "an EUI address of 6 bytes",
                interface { $0.euiAddress = [0, 0, 0x5E, 0, 0x53, 1] },
                .badOptionValue
            ),
            Refusal(
                "an MD5 hash of 4 bytes",
                packet { $0.hashes = [.init(algorithm: 3, value: [1, 2, 3, 4])] },
                .badOptionValue
            ),
            Refusal(
                "a TC verdict of 9 bytes",
                packet { $0.verdicts = [.init(type: 1, value: zeros(9))] },
                .badOptionValue
            ),
            Refusal(
                "a body that was skipped",
                .other(PcapngOtherBlock(blockType: 0xBAD, content: .skipped(bodyLength: 4))),
                .otherBlockWithoutBody
            ),
            Refusal(
                "a body of 5 bytes",
                .other(PcapngOtherBlock(blockType: 0xBAD, body: [1, 2, 3, 4, 5])),
                .bodyNotAligned
            ),
            Refusal(
                "a body over the limit",
                .other(PcapngOtherBlock(blockType: 0xBAD, body: zeros(PcapngLimits.blockBytes - 8))),
                .blockTooLarge
            ),
        ] + reservedTypes.map { type in
            Refusal(
                "an other block of type \(type)",
                .other(PcapngOtherBlock(blockType: type, body: [])),
                .reservedBlockType
            )
        }
    }()

    static let reservedTypes: [UInt32] = [
        0, 0x0A0D_0D0A, 1, 2, 6, 0x0A, 0x0A0D_0A00, 0x0A0D_0AFF, 0x000A_0D0A, 0xFF0A_0D0A, 0x000A_0D0D, 0xFF0A_0D0D,
        0x0D0D_0A00, 0x0D0D_0AFF,
    ]
}
