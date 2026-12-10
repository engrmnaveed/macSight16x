// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Reads a pcapng file one block at a time, as hostile input.
///
/// It follows the IETF draft "PCAP Now Generic (pcapng) Capture File Format" (draft-ietf-opsawg-pcapng-06). Before it
/// reads a block it checks the block's length against what is left of the file, against the block's fixed fields and
/// against `PcapngLimits.blockBytes`, and after it the length at the block's end against the one at its start. Inside
/// a block it checks every length again before it reads. It never traps and never reads out of bounds. It holds one
/// block and a table of the section's interfaces at a time, and what it returns keeps the block's bytes as they were
/// (text included), so its memory stays under `PcapngLimits.readerMemoryBytes` and a file is never loaded whole.
///
/// It reads section headers, interface descriptions and enhanced packets. Any other block it skips by its length,
/// unread, and counts in `report`, unless it was asked to keep blocks of that type. A section of a version it does
/// not read is skipped by its stated length, or block by block when none is stated. It stops at the first error,
/// keeps failing with it, and says in `report` where and why it stopped.
public struct PcapngReader: Sendable {
    /// How the blocks after the last section header are read.
    private enum Mode {
        /// A section of version 1.0, or 1.2 read as 1.0.
        case readable
        /// A section of another version that states no length: its blocks are passed over by their lengths.
        case walking
        /// A section of another version was passed over by its stated length: a section header or the end follows.
        case afterSkippedSection
    }

    private var source: any ByteSource
    private let keptTypes: Set<UInt32>
    /// The byte order of the section being read; nil before the first section header.
    private var order: PcapngByteOrder?
    private var mode = Mode.readable
    /// The interfaces of the section being read, numbered from zero.
    private var interfaces: [PcapngPacketContext] = []
    /// The length the section header states, if it states one.
    private var statedSectionLength: UInt64?
    /// The bytes of the section read so far, after its header.
    private var sectionBytes: UInt64 = 0
    /// The offset of the block being read.
    private var blockStart = 0
    /// The block being read. Kept between blocks so that it reuses its memory.
    private var buffer: [UInt8] = []

    /// What the reader has passed over without showing, and where and why it stopped.
    public private(set) var report = PcapngReadReport()

    /// A reader of bytes in memory. It keeps the bodies of other blocks of `types`, except types the writer may not
    /// write, such as decryption secrets.
    public init(bytes: [UInt8], keepingBodiesOf types: Set<UInt32> = []) {
        source = MemorySource(bytes: bytes)
        keptTypes = types
    }

    /// A reader of an open regular file, from its start, a piece at a time. It keeps the bodies of other blocks of
    /// `types`, except types the writer may not write, such as decryption secrets.
    public init(fileHandle: FileHandle, keepingBodiesOf types: Set<UInt32> = []) throws(PcapngReadError) {
        source = try FileSource(handle: fileHandle)
        keptTypes = types
    }

    /// How many bytes of the file have been read or skipped.
    public var offset: Int {
        source.position
    }

    /// The file source's whole read-ahead buffer, or nil when reading bytes in memory. A seam for tests only.
    var readAheadStorage: [UInt8]? {
        (source as? FileSource)?.readAheadStorage
    }

    /// The next block, or nil at the end of the file.
    public mutating func next() throws(PcapngReadError) -> PcapngBlock? {
        if let stop = report.stop {
            throw stop.reason
        }
        do throws(PcapngReadError) {
            return try readBlock()
        } catch {
            report.stop = PcapngReadReport.Stop(offset: blockStart, reason: error)
            throw error
        }
    }

    /// How to read a packet of the section being read: its interface's link type, snapshot length and clock.
    public func context(of packet: PcapngPacket) -> PcapngPacketContext? {
        let index = Int(packet.interfaceID)
        return index < interfaces.count ? interfaces[index] : nil
    }

    private mutating func readBlock() throws(PcapngReadError) -> PcapngBlock? {
        blockStart = source.position
        let left = source.remaining
        guard left > 0 else {
            guard order != nil else { throw .truncated }
            try endSection()
            return nil
        }
        guard left >= BlockType.minimumBytes else { throw mode == .readable ? .truncated : .unreadableSection }
        buffer.removeAll(keepingCapacity: true)
        try source.read(BlockType.headerBytes, appendingTo: &buffer)
        // The section header's type reads the same in either byte order.
        if PcapngByteOrder.bigEndian.load(buffer, at: 0, width: 4) == UInt64(BlockType.sectionHeader) {
            return try readSectionHeader(left: left)
        }
        guard let order else { throw .notPcapng }
        // What follows a section passed over by its stated length must be a section header or the end.
        guard mode != .afterSkippedSection else { throw .unreadableSection }
        let type = UInt32(truncatingIfNeeded: order.load(buffer, at: 0, width: 4))
        let length = Int(order.load(buffer, at: 4, width: 4))
        if type == BlockType.decryptionSecrets {
            // Its bytes are never read: whatever the read-ahead buffer already holds of its body is zeroed now.
            source.clear(length - BlockType.minimumBytes)
        }
        guard mode == .readable else {
            return try walk(type: type, length: length, left: left, order: order)
        }
        let block = try readInSection(type: type, length: length, left: left, order: order)
        try countInSection(length)
        return block
    }

    /// Reads a block of a section of a version this reader reads: an interface or a packet, a block it was asked to
    /// keep, or else a block it skips by its length and counts.
    private mutating func readInSection(
        type: UInt32,
        length: Int,
        left: Int,
        order: PcapngByteOrder
    ) throws(PcapngReadError) -> PcapngBlock {
        switch type {
        case BlockType.interfaceDescription:
            try readWhole(length: length, minimum: BlockType.interfaceMinimumBytes, left: left, order: order)
            guard interfaces.count < PcapngLimits.interfacesPerSection else { throw .tooManyInterfaces }
            var cursor = body(length: length, order: order)
            let interface = try BlockParser.interface(&cursor)
            interfaces.append(PcapngPacketContext(interface: interface))
            return .interface(interface)
        case BlockType.enhancedPacket:
            try readWhole(length: length, minimum: BlockType.packetMinimumBytes, left: left, order: order)
            var cursor = body(length: length, order: order)
            return try .packet(BlockParser.packet(&cursor, interfaceCount: interfaces.count))
        default:
            guard keptTypes.contains(type), !BlockType.isReservedForWriting(type) else {
                try skipWhole(length: length, left: left, order: order)
                report.skipped.count(type)
                let content = PcapngOtherBlock.Content.skipped(bodyLength: length - BlockType.minimumBytes)
                return .other(PcapngOtherBlock(blockType: type, content: content))
            }
            try readWhole(length: length, minimum: BlockType.minimumBytes, left: left, order: order)
            let body = PcapngBytes(Array(buffer[BlockType.headerBytes ..< length - BlockType.trailerBytes]))
            return .other(PcapngOtherBlock(blockType: type, content: .kept(body), fromFile: true))
        }
    }

    /// Passes over a block of a section of a version this reader does not read. A block it cannot pass over makes
    /// the section unreadable, whatever was wrong with the block.
    private mutating func walk(
        type: UInt32,
        length: Int,
        left: Int,
        order: PcapngByteOrder
    ) throws(PcapngReadError) -> PcapngBlock {
        do throws(PcapngReadError) {
            try skipWhole(length: length, left: left, order: order)
        } catch {
            throw .unreadableSection
        }
        report.unreadableSectionBytes += length
        let content = PcapngOtherBlock.Content.inUnreadableSection(bodyLength: length - BlockType.minimumBytes)
        return .other(PcapngOtherBlock(blockType: type, content: content))
    }
}

extension PcapngReader {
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
        guard major == 1, minor == 0 || minor == 2 else {
            return try skipSection(headerLength: length, stated: stated)
        }
        mode = .readable
        // All ones is -1, a length not stated. Any other negative length is no length.
        if stated != UInt64.max {
            guard stated < 1 << 63 else { throw .sectionLengthDisagrees }
            statedSectionLength = stated
        }
        return try .section(BlockParser.section(&cursor))
    }

    /// Starts passing over a section of a version this reader does not read: by its stated length when the header
    /// states one that fits in what is left, or else block by block.
    private mutating func skipSection(headerLength: Int, stated: UInt64) throws(PcapngReadError) -> PcapngBlock {
        report.unreadableSections += 1
        report.unreadableSectionBytes += headerLength
        if stated < 1 << 63 {
            guard stated <= UInt64(source.remaining) else { throw .unreadableSection }
            let length = Int(stated)
            // Whatever the read-ahead buffer holds of the section is zeroed, as it is never read.
            source.clear(length)
            try source.skip(length)
            report.unreadableSectionBytes += length
            mode = .afterSkippedSection
        } else {
            mode = .walking
        }
        let content = PcapngOtherBlock.Content.inUnreadableSection(bodyLength: headerLength - BlockType.minimumBytes)
        return .other(PcapngOtherBlock(blockType: BlockType.sectionHeader, content: content))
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
