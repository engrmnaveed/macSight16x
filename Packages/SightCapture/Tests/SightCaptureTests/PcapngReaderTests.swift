// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// A file built by hand to break one rule, and the refusal it must get.
struct Fault: CustomTestStringConvertible, Sendable {
    let name: String
    let bytes: [UInt8]
    let error: PcapngReadError

    init(_ name: String, _ bytes: [UInt8], _ error: PcapngReadError) {
        self.name = name
        self.bytes = bytes
        self.error = error
    }

    var testDescription: String {
        name
    }
}

/// Each rule the reader enforces, one file built by hand for each.
struct PcapngReaderTests {
    static let framing: [Fault] = [
        Fault("an empty file", [], .truncated),
        Fault("fewer bytes than a block", Array(Raw.header.prefix(11)), .truncated),
        Fault("bytes after the last block, too few for one", Raw.header + [0, 0, 0, 0, 0, 0, 0, 0], .truncated),
        Fault("an interface first", Raw.interface(), .notPcapng),
        Fault("text first", Array("GET / HTTP/1.1\r\n\r\n".utf8), .notPcapng),
        Fault("a magic number in neither order", Raw.sectionHeader(magic: 0x1A2B_3C4E), .badByteOrderMagic),
        Fault("a section header of 24 bytes", Raw.sectionHeader(length: 24, trailer: 28), .blockTooShort),
        Fault("a section header of length 0", Raw.sectionHeader(length: 0), .blockTooShort),
        Fault("an interface of 16 bytes", Raw.header + Raw.interface(length: 16), .blockTooShort),
        Fault("a packet of 28 bytes", Raw.headerAndInterface + Raw.packet(length: 28), .blockTooShort),
        Fault("a block of 8 bytes", Raw.header + Raw.block(0x99, [], length: 8), .blockTooShort),
        Fault("a block of length 0", Raw.header + Raw.block(0x99, [], length: 0), .blockTooShort),
        Fault("a section header of 30 bytes", Raw.sectionHeader(length: 30) + [0, 0], .lengthNotMultipleOfFour),
        Fault("a block of 13 bytes", Raw.header + Raw.block(0x99, [1], length: 13), .lengthNotMultipleOfFour),
        Fault("a length of all ones", Raw.header + Raw.block(0x99, [], length: 0xFFFF_FFFF), .lengthNotMultipleOfFour),
        Fault("a length past the end", Raw.header + Raw.block(0x99, [], length: 16), .lengthPastEnd),
        Fault("the largest length", Raw.header + Raw.block(0x99, [], length: 0xFFFF_FFFC), .lengthPastEnd),
        Fault("a section header past the end", Raw.sectionHeader(length: 32), .lengthPastEnd),
        Fault("a packet past the end", Raw.headerAndInterface + Raw.packet(length: 36), .lengthPastEnd),
        Fault("a closing length 4 more", Raw.header + Raw.block(0x99, [], trailer: 16), .lengthsDisagree),
        Fault("a closing length of 0", Raw.headerAndInterface + Raw.packet(trailer: 0), .lengthsDisagree),
        Fault("a section header's closing length", Raw.sectionHeader(trailer: 32), .lengthsDisagree),
        Fault("an interface's closing length", Raw.header + Raw.interface(trailer: 24), .lengthsDisagree),
    ]

    @Test(arguments: framing)
    func `a block whose framing is wrong is refused before its body is read`(_ fault: Fault) {
        #expect(readAll(fault.bytes).error == fault.error)
    }

    static let tooLarge: [Fault] = {
        let large = [UInt8](repeating: 0x42, count: PcapngLimits.blockBytes)
        return [
            Fault("a packet over the limit", Raw.headerAndInterface + Raw.packet(data: large), .blockTooLarge),
            Fault(
                "an interface over the limit",
                Raw.header + Raw.interface(options: Raw.option(2, [1]) + large),
                .blockTooLarge
            ),
            Fault("a section header over the limit", Raw.sectionHeader(options: large), .blockTooLarge),
        ]
    }()

    @Test(arguments: tooLarge)
    func `a block over the size limit is refused before it is read`(_ fault: Fault) {
        #expect(readAll(fault.bytes).error == fault.error)
    }

    @Test func `a block over the size limit that is not read is skipped by its length`() {
        let large = [UInt8](repeating: 0x42, count: 3 * PcapngLimits.blockBytes)
        let bytes = Raw.header + Raw.block(0x0000_0BAD, large) + Raw.interface()
        let read = readAll(bytes)

        #expect(read.error == nil)
        #expect(read.blocks.count == 3)
        #expect(read.blocks[1] == .other(PcapngOtherBlock(
            blockType: 0x0000_0BAD,
            content: .skipped(bodyLength: large.count)
        )))
        // Asked to keep it, the reader refuses it rather than hold more than the limit.
        #expect(readAll(bytes, keeping: [0x0000_0BAD]).error == .blockTooLarge)
    }

    static let packets: [Fault] = [
        Fault("a packet before any interface", Raw.header + Raw.packet(data: [1]), .unknownInterface),
        Fault("a packet on interface 1 of 1", Raw.headerAndInterface + Raw.packet(interface: 1), .unknownInterface),
        Fault(
            "a packet on the largest interface",
            Raw.headerAndInterface + Raw.packet(interface: .max),
            .unknownInterface
        ),
        Fault(
            "a captured length one past",
            Raw.headerAndInterface + Raw.packet(data: [1, 2, 3, 4], capturedLength: 5),
            .packetPastBlock
        ),
        Fault(
            "a captured length of all ones",
            Raw.headerAndInterface + Raw.packet(capturedLength: .max),
            .packetPastBlock
        ),
        Fault(
            "a captured length past the options",
            Raw.headerAndInterface + Raw.packet(data: [1], capturedLength: 9, options: Raw.endOfOptions()),
            .packetPastBlock
        ),
    ]

    @Test(arguments: packets)
    func `a packet is refused if its data runs past its block or its interface is not described`(_ fault: Fault) {
        #expect(readAll(fault.bytes).error == fault.error)
    }

    @Test func `interfaces belong to their section`() {
        let bytes = Raw.headerAndInterface + Raw.packet(interface: 0) + Raw.header + Raw.packet(interface: 0)
        let read = readAll(bytes)

        #expect(read.blocks.count == 4)
        #expect(read.error == .unknownInterface)
    }

    @Test func `the reader keeps 16 bytes for each interface`() {
        #expect(MemoryLayout<PcapngPacketContext>.stride == 16)
    }

    @Test func `more interfaces than the limit are refused`() {
        let interfaces = (0 ... PcapngLimits.interfacesPerSection).flatMap { _ in Raw.interface() }
        let read = readAll(Raw.header + interfaces)

        #expect(read.blocks.count == 1 + PcapngLimits.interfacesPerSection)
        #expect(read.error == .tooManyInterfaces)
        // A new section starts a new table.
        let sections = Raw.header + interfaces.dropLast(20) + Raw.header + Raw.interface()
        #expect(readAll(Array(sections)).error == nil)
    }

    @Test func `other blocks are skipped unread unless kept, and secrets are never kept`() {
        let secrets = Raw.block(BlockType.decryptionSecrets, Array("TLSK not a real key".utf8) + [0])
        let local = Raw.block(0x8000_0001, [1, 2, 3, 4])
        let bytes = Raw.header + secrets + local
        let skipped = readAll(bytes)
        let kept = readAll(bytes, keeping: [BlockType.decryptionSecrets, 0x8000_0001])

        #expect(skipped.blocks.dropFirst() == [
            .other(PcapngOtherBlock(blockType: BlockType.decryptionSecrets, content: .skipped(bodyLength: 20))),
            .other(PcapngOtherBlock(blockType: 0x8000_0001, content: .skipped(bodyLength: 4))),
        ])
        #expect(kept.blocks.dropFirst() == [
            .other(PcapngOtherBlock(blockType: BlockType.decryptionSecrets, content: .skipped(bodyLength: 20))),
            .other(PcapngOtherBlock(blockType: 0x8000_0001, body: [1, 2, 3, 4])),
        ])
    }

    static let unreadableVersions: [(UInt16, UInt16)] = [(2, 0), (1, 1), (0, 0), (1, 3), (UInt16.max, 0)]

    @Test(arguments: unreadableVersions)
    func `a section of a version this reader does not read is skipped to the next section header`(
        _ major: UInt16,
        minor: UInt16
    ) {
        let unreadable = Raw.sectionHeader(major: major, minor: minor, options: Raw.option(1, [1]))
            + Raw.interface() + Raw.packet(data: [1]) + Raw.block(0x99, [])
        let bytes = unreadable + Raw.headerAndInterface + Raw.packet(data: [2])
        let read = readAll(bytes)

        #expect(read.error == nil)
        #expect(read.blocks.prefix(4) == [
            .other(PcapngOtherBlock(blockType: BlockType.sectionHeader, content: .inUnreadableSection(bodyLength: 24))),
            .other(PcapngOtherBlock(
                blockType: BlockType.interfaceDescription,
                content: .inUnreadableSection(bodyLength: 8)
            )),
            .other(PcapngOtherBlock(
                blockType: BlockType.enhancedPacket,
                content: .inUnreadableSection(bodyLength: 24)
            )),
            .other(PcapngOtherBlock(blockType: 0x99, content: .inUnreadableSection(bodyLength: 0))),
        ])
        #expect(read.blocks.count == 7)
        #expect(read.report.unreadableSections == 1)
        #expect(read.report.unreadableSectionBytes == unreadable.count)
        #expect(read.report.skipped.total == 0)
        // With no length stated, a block that cannot be passed over makes the section unreadable.
        let broken = Raw.sectionHeader(major: major, minor: minor) + Raw.block(0x99, [], trailer: 0)
        #expect(readAll(broken).error == .unreadableSection)
        let cut = Raw.sectionHeader(major: major, minor: minor) + [0, 0, 0, 0]
        #expect(readAll(cut).error == .unreadableSection)
    }

    @Test(arguments: unreadableVersions)
    func `the length a section of another version states is never used to skip it`(_ major: UInt16, minor: UInt16) {
        // Eight bytes that are not blocks: whatever length the header states, the walk meets them and stops.
        let garbage: [UInt8] = [9, 9, 9, 9, 9, 9, 9, 9]
        for stated: UInt64 in [8, 4, 0, UInt64.max, UInt64(bitPattern: -2), 1 << 62] {
            let file = Raw.sectionHeader(major: major, minor: minor, sectionLength: stated) + garbage
                + Raw.headerAndInterface
            let read = readAll(file)
            #expect(read.error == .unreadableSection, "stated \(stated)")
            #expect(read.report.stop == PcapngReadReport.Stop(offset: 28, reason: .unreadableSection))
        }
        // Blocks are walked by their own lengths, whatever the header states.
        let walkable = Raw.interface() + Raw.packet(data: [1])
        for stated: UInt64 in [0, 4, UInt64(walkable.count), 1 << 62] {
            let file = Raw.sectionHeader(major: major, minor: minor, sectionLength: stated) + walkable
                + Raw.headerAndInterface
            let read = readAll(file)
            #expect(read.error == nil, "stated \(stated)")
            #expect(read.blocks.count == 5)
            #expect(read.report.unreadableSectionBytes == 28 + walkable.count)
        }
    }

    @Test func `a section's stated length must be its length`() {
        let body = Raw.interface() + Raw.packet(data: [1, 2, 3])
        let length = UInt64(body.count)
        func file(_ stated: UInt64, then rest: [UInt8] = []) -> [UInt8] {
            Raw.sectionHeader(sectionLength: stated) + body + rest
        }

        #expect(readAll(file(length)).error == nil)
        #expect(readAll(file(length, then: Raw.header)).error == nil)
        #expect(readAll(file(length - 4)).error == .sectionLengthDisagrees)
        #expect(readAll(file(length + 4)).error == .sectionLengthDisagrees)
        #expect(readAll(file(length + 4, then: Raw.header)).error == .sectionLengthDisagrees)
        #expect(readAll(file(0)).error == .sectionLengthDisagrees)
        #expect(readAll(file(UInt64(bitPattern: -1))).error == nil)
        // A negative length other than -1 is refused at the header, before any block of its section.
        for negative: Int64 in [-2, Int64.min] {
            let read = readAll(file(UInt64(bitPattern: negative)))
            #expect(read.error == .sectionLengthDisagrees)
            #expect(read.blocks.isEmpty)
        }
        // A short stated length is refused at the block that passes it, not at the end.
        #expect(readAll(file(20)).blocks.count == 2)
    }

    @Test func `after a refusal the reader keeps failing with it, and says how far it got`() throws {
        let bytes = Raw.headerAndInterface + Raw.block(0x99, [], trailer: 0) + Raw.packet()
        var reader = PcapngReader(bytes: bytes)
        _ = try reader.next()
        _ = try reader.next()
        #expect(throws: PcapngReadError.lengthsDisagree) { try reader.next() }
        #expect(throws: PcapngReadError.lengthsDisagree) { try reader.next() }
        #expect(reader.offset == Raw.headerAndInterface.count + 12)
    }

    @Test func `no refusal carries anything from the file`() {
        let marker = "MARKER-7f3a"
        let options = Raw.option(1, Array(marker.utf8)) + Raw.option(3, Array(marker.utf8)) + Raw.option(
            3,
            Array(marker.utf8)
        )
        let read = readAll(Raw.sectionHeader(options: options))

        #expect(read.error == .repeatedOption)
        for error in PcapngReadError.allCases {
            #expect(Mirror(reflecting: error).children.isEmpty)
            #expect(!"\(error)".contains(marker))
            #expect(!String(reflecting: error).contains(marker))
        }
        for error in PcapngWriteError.allCases {
            #expect(Mirror(reflecting: error).children.isEmpty)
        }
    }

    @Test func `a cursor and a source refuse to read past their end, whatever the parser asked`() throws {
        let bytes: [UInt8] = [1, 2, 3, 4, 5, 6]
        var cursor = BlockCursor(bytes, from: 2, to: 5, order: .littleEndian, whenShort: .badOptionLength)
        #expect(throws: PcapngReadError.badOptionLength) { try cursor.uint32() }
        #expect(try cursor.uint16() == 0x0403)
        #expect(throws: PcapngReadError.badOptionLength) { try cursor.bytes(2) }
        #expect(throws: PcapngReadError.badOptionLength) { try cursor.skip(-1) }
        #expect(throws: PcapngReadError.badOptionLength) { try cursor.cursor(2, whenShort: .blockTooShort) }
        #expect(try cursor.uint8() == 5)
        #expect(throws: PcapngReadError.badOptionLength) { try cursor.uint8() }
        // A stretch outside the bytes is cut to them.
        let outside = BlockCursor(bytes, from: 4, to: 100, order: .bigEndian, whenShort: .blockTooShort)
        #expect(outside.remaining == 2)

        var source = MemorySource(bytes: bytes)
        var buffer: [UInt8] = []
        #expect(throws: PcapngReadError.truncated) { try source.read(7, appendingTo: &buffer) }
        #expect(throws: PcapngReadError.truncated) { try source.skip(-1) }
        try source.skip(5)
        #expect(throws: PcapngReadError.truncated) { try source.read(2, appendingTo: &buffer) }
        #expect(throws: PcapngReadError.truncated) { try source.readWord() }
        #expect(buffer.isEmpty)
        var words = MemorySource(bytes: [1, 2, 3, 4, 5])
        #expect(try words.readWord() == 0x0102_0304)
        #expect(words.position == 4)
    }
}
