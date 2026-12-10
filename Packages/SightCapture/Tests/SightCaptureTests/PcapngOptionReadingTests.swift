// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// An option of one block with a fixed length, and that length.
struct FixedLength: Sendable {
    let block: String
    let code: UInt16
    let length: Int

    init(_ block: String, _ code: UInt16, _ length: Int) {
        self.block = block
        self.code = code
        self.length = length
    }
}

/// Each rule the reader enforces inside a block's option list, one file built by hand for each.
struct PcapngOptionReadingTests {
    static let options: [Fault] = {
        let lengthPast = Raw.u16(2) + Raw.u16(9) + [1, 2, 3, 4]
        let endWithLength = Raw.u16(0) + Raw.u16(4) + [0, 0, 0, 0]
        let afterEnd = Raw.endOfOptions() + Raw.option(1, [1])
        let onePast = Raw.u16(2) + Raw.u16(5) + [1, 2, 3, 4]
        return [
            Fault("an option five past the block", Raw.sectionHeader(options: lengthPast), .optionOverrunsBlock),
            Fault("an option one past the block", Raw.sectionHeader(options: onePast), .optionOverrunsBlock),
            Fault(
                "an option of the largest length",
                Raw.sectionHeader(options: Raw.u16(1) + Raw.u16(.max)),
                .optionOverrunsBlock
            ),
            Fault(
                "a packet option past the block",
                Raw.headerAndInterface + Raw.packet(options: lengthPast),
                .optionOverrunsBlock
            ),
            Fault(
                "an interface option past the block",
                Raw.header + Raw.interface(options: lengthPast),
                .optionOverrunsBlock
            ),
            Fault("an end marker with a length", Raw.sectionHeader(options: endWithLength), .badOptionLength),
            Fault("an option after the end marker", Raw.sectionHeader(options: afterEnd), .bytesAfterEndOfOptions),
            Fault(
                "zeros after the end marker",
                Raw.sectionHeader(options: Raw.endOfOptions() + [0, 0, 0, 0]),
                .bytesAfterEndOfOptions
            ),
            Fault(
                "513 comments",
                Raw.sectionHeader(options: (0 ... PcapngLimits.optionsPerBlock).flatMap { _ in Raw.option(1, []) }),
                .tooManyOptions
            ),
            Fault("two shb_os", Raw.sectionHeader(options: Raw.option(3, [1]) + Raw.option(3, [2])), .repeatedOption),
            Fault(
                "two if_tsresol",
                Raw.header + Raw.interface(options: Raw.option(9, [6]) + Raw.option(9, [9])),
                .repeatedOption
            ),
            Fault(
                "two if_tsoffset",
                Raw.header + Raw.interface(options: Raw.option(14, Raw.u64(1)) + Raw.option(14, Raw.u64(2))),
                .repeatedOption
            ),
            Fault(
                "two if_filter",
                Raw.header + Raw.interface(options: Raw.option(11, [0]) + Raw.option(11, [0])),
                .repeatedOption
            ),
            Fault(
                "two epb_flags",
                Raw.headerAndInterface + Raw.packet(options: Raw.option(2, Raw.u32(1)) + Raw.option(2, Raw.u32(2))),
                .repeatedOption
            ),
            Fault(
                "a custom option of 3 bytes",
                Raw.sectionHeader(options: Raw.option(2988, [0, 0, 1])),
                .badOptionLength
            ),
            Fault(
                "a CRC32 hash of 5 bytes",
                Raw.headerAndInterface + Raw.packet(options: Raw.option(3, [2, 1, 2, 3, 4, 5])),
                .badOptionLength
            ),
            Fault("an empty hash", Raw.headerAndInterface + Raw.packet(options: Raw.option(3, [])), .badOptionLength),
            Fault(
                "an XDP verdict of 4 bytes",
                Raw.headerAndInterface + Raw.packet(options: Raw.option(7, [2, 0, 0, 0, 2])),
                .badOptionLength
            ),
            Fault(
                "an empty verdict",
                Raw.headerAndInterface + Raw.packet(options: Raw.option(7, [])),
                .badOptionLength
            ),
        ]
    }()

    @Test(arguments: options)
    func `an option list that breaks a rule is refused`(_ fault: Fault) {
        #expect(readAll(fault.bytes).error == fault.error)
    }

    /// Every option with a fixed length, by block, and that length.
    static let fixedLengths: [FixedLength] = [
        FixedLength("interface", 4, 8), FixedLength("interface", 5, 17), FixedLength("interface", 6, 6),
        FixedLength("interface", 7, 8), FixedLength("interface", 8, 8), FixedLength("interface", 9, 1),
        FixedLength("interface", 13, 1), FixedLength("interface", 14, 8), FixedLength("interface", 16, 8),
        FixedLength("interface", 17, 8), FixedLength("packet", 2, 4), FixedLength("packet", 4, 8),
        FixedLength("packet", 5, 8), FixedLength("packet", 6, 4), FixedLength("packet", 8, 8),
    ]

    /// A file whose interface or packet, as the case says, carries this one option.
    static func file(_ fixed: FixedLength, option: [UInt8]) -> [UInt8] {
        fixed.block == "interface"
            ? Raw.header + Raw.interface(options: option)
            : Raw.headerAndInterface + Raw.packet(options: option)
    }

    @Test(arguments: fixedLengths)
    func `an option of a fixed length is refused one byte shorter or longer`(_ fixed: FixedLength) {
        for wrong in [fixed.length - 1, fixed.length + 1, 0] {
            let option = Raw.option(fixed.code, [UInt8](repeating: 7, count: wrong))
            #expect(
                readAll(Self.file(fixed, option: option)).error == .badOptionLength,
                "code \(fixed.code), \(wrong) bytes"
            )
        }
        let right = Raw.option(fixed.code, [UInt8](repeating: 7, count: fixed.length))
        #expect(readAll(Self.file(fixed, option: right)).error == nil, "code \(fixed.code)")
    }

    @Test(arguments: PcapngByteOrder.allCases)
    func `options are read in the section's byte order`(_ order: PcapngByteOrder) {
        let options = Raw.option(14, Raw.u64(UInt64(bitPattern: -5), order), order) + Raw.option(9, [0x8A], order)
            + Raw.endOfOptions(order)
        let packetOptions = Raw.option(8, Raw.u32(1234, order) + Raw.u32(5, order), order)
            + Raw.option(2989, Raw.u32(32473, order) + [7], order)
        let bytes = Raw.sectionHeader(order) + Raw.interface(order, options: options)
            + Raw.packet(order, timestamp: 0x0000_0001_0000_0002, data: [1], options: packetOptions)
        let read = readAll(bytes)

        #expect(read.error == nil)
        guard case let .interface(interface) = read.blocks[1], case let .packet(packet) = read.blocks[2] else {
            Issue.record("wrong blocks")
            return
        }
        #expect(interface.timestampOffset == -5)
        #expect(interface.timestampResolution == .binary(exponent: 10))
        #expect(packet.timestamp == 0x0000_0001_0000_0002)
        #expect(packet.processes == [PcapngPacket.ProcessThread(processID: 1234, threadID: 5)])
        #expect(packet.custom == [PcapngCustomOption(enterpriseNumber: 32473, isCopyable: true, value: .binary([7]))])
    }

    @Test func `an option list need not end with the marker, and repeatable options repeat`() {
        let addresses = Raw.option(4, [192, 0, 2, 1, 255, 255, 255, 0]) + Raw.option(
            4,
            [192, 0, 2, 2, 255, 255, 255, 0]
        )
        let interface = Raw.interface(options: addresses)
        let processes = Raw.option(8, Raw.u32(1) + Raw.u32(0)) + Raw.option(8, Raw.u32(2) + Raw.u32(0))
        let packet = Raw.packet(options: processes + Raw.option(1, []))
        let read = readAll(Raw.header + interface + packet)

        #expect(read.error == nil)
        guard case let .interface(described) = read.blocks[1], case let .packet(seen) = read.blocks[2] else {
            Issue.record("wrong blocks")
            return
        }
        #expect(described.ipv4Addresses.count == 2)
        #expect(seen.processes.map(\.processID) == [1, 2])
        #expect(seen.comments == [ObservedString("")])
    }

    @Test func `the interface's reserved field is ignored, and unknown or local codes go to others`() {
        let interface = Raw.interface(
            reserved: 0xBEEF,
            options: Raw.option(10, [0, 0, 0, 1]) + Raw.option(0x8000, [1, 2]) + Raw.option(99, [])
        )
        let read = readAll(Raw.header + interface)

        #expect(read.error == nil)
        guard case let .interface(described) = read.blocks[1] else {
            Issue.record("not an interface")
            return
        }
        #expect(described.others == [
            PcapngOption(code: 10, value: [0, 0, 0, 1]),
            PcapngOption(code: 0x8000, value: [1, 2]),
            PcapngOption(code: 99, value: []),
        ])
    }

    @Test func `options that leave fewer than four bytes are refused`() {
        var cursor = BlockCursor([1, 0], from: 0, to: 2, order: .littleEndian, whenShort: .blockTooShort)
        var common = CommonOptions()
        #expect(throws: PcapngReadError.optionOverrunsBlock) {
            try OptionList.read(&cursor, once: [], common: &common) { _, _ throws(PcapngReadError) in false }
        }
    }
}
