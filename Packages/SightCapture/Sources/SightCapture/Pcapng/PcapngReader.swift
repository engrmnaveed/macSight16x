// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Reads a pcapng file one block at a time, as hostile input.
///
/// It follows the IETF draft "PCAP Now Generic (pcapng) Capture File Format" (draft-ietf-opsawg-pcapng-06). Before it
/// reads a block it checks the block's length against what is left of the file, against the block's fixed fields and
/// against `PcapngLimits.blockBytes`, and after it the length at the block's end against the one at its start. Inside
/// a block it checks every length again before it reads. It never traps and never reads out of bounds; it holds one
/// block and a table of the section's interfaces at a time, so its memory stays under
/// `PcapngLimits.readerMemoryBytes` whatever the file holds, and a file is never loaded whole.
///
/// It reads section headers, interface descriptions and enhanced packets. Any other block it skips by its length,
/// unread, unless it was asked to keep blocks of that type; a section of a version it does not read is skipped
/// whole, up to the next section header. It stops at the first error and keeps failing with it.
public struct PcapngReader: Sendable {
    private var source: any ByteSource
    private let keptTypes: Set<UInt32>
    /// The byte order of the section being read; nil before the first section header.
    private var order: PcapngByteOrder?
    /// Whether the section being read is of a version this reader reads.
    private var readable = false
    /// The interfaces of the section being read, numbered from zero.
    private var interfaces: [PcapngPacketContext] = []
    /// The length the section header states, if it states one.
    private var statedSectionLength: UInt64?
    /// The bytes of the section read so far, after its header.
    private var sectionBytes: UInt64 = 0
    /// The block being read. Kept between blocks so that it reuses its memory.
    private var buffer: [UInt8] = []
    private var failure: PcapngReadError?

    /// A reader of bytes in memory. It keeps the bodies of other blocks of `types`, except decryption secrets.
    public init(bytes: [UInt8], keepingBodiesOf types: Set<UInt32> = []) {
        source = MemorySource(bytes: bytes)
        keptTypes = types
    }

    /// A reader of an open regular file, from its start, a piece at a time. It keeps the bodies of other blocks of
    /// `types`, except decryption secrets.
    public init(fileHandle: FileHandle, keepingBodiesOf types: Set<UInt32> = []) throws(PcapngReadError) {
        source = try FileSource(handle: fileHandle)
        keptTypes = types
    }

    /// How many bytes of the file have been read or skipped.
    public var offset: Int {
        source.position
    }

    /// The next block, or nil at the end of the file.
    public mutating func next() throws(PcapngReadError) -> PcapngBlock? {
        if let failure {
            throw failure
        }
        do throws(PcapngReadError) {
            return try readBlock()
        } catch {
            failure = error
            throw error
        }
    }

    /// How to read a packet of the section being read: its interface's link type, snapshot length and clock.
    public func context(of packet: PcapngPacket) -> PcapngPacketContext? {
        let index = Int(packet.interfaceID)
        return index < interfaces.count ? interfaces[index] : nil
    }

    private mutating func readBlock() throws(PcapngReadError) -> PcapngBlock? {
        let left = source.remaining
        guard left > 0 else {
            guard order != nil else { throw .truncated }
            try endSection()
            return nil
        }
        guard left >= BlockType.minimumBytes else { throw .truncated }
        buffer.removeAll(keepingCapacity: true)
        try source.read(BlockType.headerBytes, appendingTo: &buffer)
        // The section header's type reads the same in either byte order.
        if PcapngByteOrder.bigEndian.load(buffer, at: 0, width: 4) == UInt64(BlockType.sectionHeader) {
            return try readSectionHeader(left: left)
        }
        guard let order else { throw .notPcapng }
        let type = UInt32(truncatingIfNeeded: order.load(buffer, at: 0, width: 4))
        let length = Int(order.load(buffer, at: 4, width: 4))
        let block: PcapngBlock
        if readable, type == BlockType.interfaceDescription {
            try readWhole(length: length, minimum: BlockType.interfaceMinimumBytes, left: left, order: order)
            guard interfaces.count < PcapngLimits.interfacesPerSection else { throw .tooManyInterfaces }
            var cursor = body(length: length, order: order)
            let interface = try BlockParser.interface(&cursor)
            interfaces.append(PcapngPacketContext(interface: interface))
            block = .interface(interface)
        } else if readable, type == BlockType.enhancedPacket {
            try readWhole(length: length, minimum: BlockType.packetMinimumBytes, left: left, order: order)
            var cursor = body(length: length, order: order)
            block = try .packet(BlockParser.packet(&cursor, interfaceCount: interfaces.count))
        } else if readable, keptTypes.contains(type), type != BlockType.decryptionSecrets {
            try readWhole(length: length, minimum: BlockType.minimumBytes, left: left, order: order)
            let body = Array(buffer[BlockType.headerBytes ..< length - BlockType.trailerBytes])
            block = .other(PcapngOtherBlock(blockType: type, content: .kept(body)))
        } else {
            try skipWhole(length: length, left: left, order: order)
            let bodyLength = length - BlockType.minimumBytes
            let content: PcapngOtherBlock.Content = readable
                ? .skipped(bodyLength: bodyLength)
                : .inUnreadableSection(bodyLength: bodyLength)
            block = .other(PcapngOtherBlock(blockType: type, content: content))
        }
        try countInSection(length)
        return block
    }

    /// Reads a section header, whose type is in `buffer`, and starts its section.
    private mutating func readSectionHeader(left: Int) throws(PcapngReadError) -> PcapngBlock {
        // `left` is at least a whole empty block, so the magic is there to read.
        try source.read(4, appendingTo: &buffer)
        guard let newOrder = PcapngByteOrder(magic: buffer[8 ..< 12]) else { throw .badByteOrderMagic }
        try endSection()
        let length = Int(newOrder.load(buffer, at: 4, width: 4))
        try readWhole(length: length, minimum: BlockType.sectionMinimumBytes, left: left, order: newOrder)
        var cursor = BlockCursor(buffer, from: 12, to: length - 4, order: newOrder, whenShort: .blockTooShort)
        let major = try cursor.uint16()
        let minor = try cursor.uint16()
        let stated = try cursor.uint64()
        order = newOrder
        interfaces.removeAll()
        sectionBytes = 0
        statedSectionLength = nil
        // The specification asks readers to take 1.2 as 1.0, and to skip a section of a version they cannot read.
        readable = major == 1 && (minor == 0 || minor == 2)
        guard readable else {
            let content = PcapngOtherBlock.Content.inUnreadableSection(bodyLength: length - BlockType.minimumBytes)
            return .other(PcapngOtherBlock(blockType: BlockType.sectionHeader, content: content))
        }
        // All ones is -1, a length not stated. Any other negative length is no length.
        if stated != UInt64.max {
            guard stated < 1 << 63 else { throw .sectionLengthDisagrees }
            statedSectionLength = stated
        }
        return try .section(BlockParser.section(&cursor))
    }

    /// Checks a block's length, then reads the rest of it into `buffer` and checks the length at its end.
    private mutating func readWhole(
        length: Int,
        minimum: Int,
        left: Int,
        order: PcapngByteOrder
    ) throws(PcapngReadError) {
        try Self.check(length, minimum: minimum, left: left)
        guard length <= PcapngLimits.blockBytes else { throw .blockTooLarge }
        if buffer.capacity < length {
            buffer.reserveCapacity(length)
        }
        try source.read(length - buffer.count, appendingTo: &buffer)
        guard Int(order.load(buffer, at: length - BlockType.trailerBytes, width: 4)) == length else {
            throw .lengthsDisagree
        }
    }

    /// Checks a block's length, then passes over its body unread and checks the length at its end.
    private mutating func skipWhole(length: Int, left: Int, order: PcapngByteOrder) throws(PcapngReadError) {
        try Self.check(length, minimum: BlockType.minimumBytes, left: left)
        try source.skip(length - BlockType.minimumBytes)
        buffer.removeAll(keepingCapacity: true)
        try source.read(BlockType.trailerBytes, appendingTo: &buffer)
        guard Int(order.load(buffer, at: 0, width: 4)) == length else { throw .lengthsDisagree }
    }

    /// Refuses a block length below the type's fixed fields, not a multiple of four, or past what is left.
    private static func check(_ length: Int, minimum: Int, left: Int) throws(PcapngReadError) {
        guard length >= minimum else { throw .blockTooShort }
        guard length % 4 == 0 else { throw .lengthNotMultipleOfFour }
        guard length <= left else { throw .lengthPastEnd }
    }

    /// A cursor over the block in `buffer`, between its length and its closing length.
    private func body(length: Int, order: PcapngByteOrder) -> BlockCursor {
        BlockCursor(
            buffer,
            from: BlockType.headerBytes,
            to: length - BlockType.trailerBytes,
            order: order,
            whenShort: .blockTooShort
        )
    }

    /// Adds a block to its section's length, refusing it if the section is now longer than its header said.
    private mutating func countInSection(_ length: Int) throws(PcapngReadError) {
        sectionBytes += UInt64(length)
        if let statedSectionLength, sectionBytes > statedSectionLength {
            throw .sectionLengthDisagrees
        }
    }

    /// Refuses the section that ends here if its header stated a length it does not have.
    private func endSection() throws(PcapngReadError) {
        if let statedSectionLength, sectionBytes != statedSectionLength {
            throw .sectionLengthDisagrees
        }
    }
}
