// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Reads a pcapng file one block at a time, as hostile input.
///
/// It follows the IETF draft "PCAP Now Generic (pcapng) Capture File Format" (draft-ietf-opsawg-pcapng-06). Before it
/// reads a block it checks the block's length against what is left of the file, against the block's fixed fields and
/// against `PcapngLimits.blockBytes`, and after it the length at the block's end against the one at its start. Inside
/// a block it checks every length again before it reads. It never traps and never reads out of bounds. Its own buffers
/// are bounded by construction (`PcapngLimits.readerBufferBytes`), and what it returns keeps no more of the file than
/// the block it came from (text included), so a file is never loaded whole.
///
/// It reads section headers, interface descriptions and packets: enhanced, simple and obsolete packet blocks. Any
/// other block it skips by its length, unread, and counts in `report`, unless it was asked to keep blocks of that
/// type. A section of a version it does not read is passed over block by block; the length its header states is never
/// trusted. It stops at the first error, keeps failing with it, and says in `report` where and why it stopped. A
/// decryption secrets block's bytes are zeroed in its read buffer as soon as the block's type is read, and the whole
/// buffer is zeroed when reading stops: at the end, at an error, or when the reader is let go.
public struct PcapngReader: Sendable {
    /// How the blocks after the last section header are read.
    private enum Mode {
        /// A section of version 1.0, or 1.2 read as 1.0.
        case readable
        /// A section of another version: its blocks are passed over by their own lengths.
        case walking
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
    /// The block being read, after its type and length, when it is read whole. Kept between blocks so that it reuses
    /// its memory.
    private var buffer: [UInt8] = []

    /// What the reader has passed over without showing, and where and why it stopped.
    public private(set) var report = PcapngReadReport()

    /// Whether the read buffer is zeroed when reading stops. Always true but in tests that look at the zeroing of a
    /// secrets block on its own. A seam for tests only.
    var zeroesBufferOnStop = true

    /// A reader of bytes in memory. It keeps the bodies of other blocks of `types`, except types the writer may not
    /// write, such as decryption secrets.
    public init(bytes: [UInt8], keepingBodiesOf types: Set<UInt32> = []) {
        source = MemorySource(bytes: bytes)
        keptTypes = types
    }

    /// A reader of an open regular file, from its start, a piece at a time. It keeps the bodies of other blocks of
    /// `types`, except types the writer may not write, such as decryption secrets.
    public init(fileHandle: FileHandle, keepingBodiesOf types: Set<UInt32> = []) throws(PcapngReadError) {
        try self.init(fileHandle: fileHandle, keepingBodiesOf: types, released: nil)
    }

    /// A reader of an open file whose read buffer, when let go, tells `released` whether it was zeroed. A seam for
    /// tests only.
    init(
        fileHandle: FileHandle,
        keepingBodiesOf types: Set<UInt32>,
        released: (@Sendable (Bool) -> Void)?
    ) throws(PcapngReadError) {
        try self.init(source: FileSource(handle: fileHandle, released: released), keepingBodiesOf: types)
    }

    /// A reader of any source. A seam for tests only, which measure the heap each time the reader asks for bytes.
    init(source: any ByteSource, keepingBodiesOf types: Set<UInt32>) {
        self.source = source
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

    /// The file source's read-ahead window: its offset in the file and the bytes it holds. A seam for tests only.
    var readAheadWindow: (start: Int, bytes: [UInt8])? {
        (source as? FileSource)?.readAheadWindow
    }

    /// The next block, or nil at the end of the file.
    public mutating func next() throws(PcapngReadError) -> PcapngBlock? {
        if let stop = report.stop {
            throw stop.reason
        }
        do throws(PcapngReadError) {
            let block = try readBlock()
            if block == nil {
                stopReading()
            }
            return block
        } catch {
            report.stop = PcapngReadReport.Stop(offset: blockStart, reason: error)
            stopReading()
            throw error
        }
    }

    /// Zeros the whole read buffer, as reading has stopped.
    private mutating func stopReading() {
        if zeroesBufferOnStop {
            source.clearAll()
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
        // The type and the length as numbers, with no buffer: a file may be all blocks of twelve bytes.
        let typeWord = try source.readWord()
        let lengthWord = try source.readWord()
        // Before any check that could stop reading, so that a secrets block anywhere is zeroed.
        clearIfSecrets(typeWord: typeWord, lengthWord: lengthWord, left: left)
        // The section header's type reads the same in either byte order.
        if typeWord == BlockType.sectionHeader {
            return try readSectionHeader(lengthWord: lengthWord, left: left)
        }
        guard let order else { throw .notPcapng }
        let type = order.number(ofWord: typeWord)
        let length = Int(order.number(ofWord: lengthWord))
        guard mode == .readable else {
            return try walk(type: type, length: length, left: left, order: order)
        }
        // A block that would make the section longer than its header said is refused before it is read or counted.
        if let statedSectionLength, sectionBytes + UInt64(length) > statedSectionLength {
            throw .sectionLengthDisagrees
        }
        let block = try readInSection(type: type, length: length, left: left, order: order)
        sectionBytes += UInt64(length)
        return block
    }

    /// If the block being read, whose type and length are the two words as the file holds them, is decryption secrets,
    /// zeros at once what the read buffer holds of its body. Before the first section header the byte order is not
    /// known, so the type is taken in either; when the length could not frame the block, everything from the block's
    /// start to the end of the buffer is zeroed.
    private mutating func clearIfSecrets(typeWord: UInt32, lengthWord: UInt32, left: Int) {
        // Runs for every block, so it compares numbers and allocates nothing.
        let found: PcapngByteOrder
        if typeWord == BlockType.decryptionSecrets, order != .littleEndian {
            found = .bigEndian
        } else if typeWord == BlockType.decryptionSecrets.byteSwapped, order != .bigEndian {
            found = .littleEndian
        } else {
            return
        }
        let length = Int(found.number(ofWord: lengthWord))
        if order != nil, length >= BlockType.minimumBytes, length % 4 == 0, length <= left {
            source.clear(from: blockStart + BlockType.headerBytes, count: length - BlockType.minimumBytes)
        } else {
            source.clear(from: blockStart, count: nil)
        }
    }

    /// Reads a block of a section of a version this reader reads: an interface, a packet of any of the three kinds of
    /// packet block, a block it was asked to keep, or else a block it skips by its length and counts.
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
            var cursor = body(order: order)
            let interface = try BlockParser.interface(&cursor)
            // The whole table at once, kept from section to section, so that it never grows past its limit.
            if interfaces.capacity < PcapngLimits.interfacesPerSection {
                interfaces.reserveCapacity(PcapngLimits.interfacesPerSection)
            }
            interfaces.append(PcapngPacketContext(interface: interface))
            return .interface(interface)
        case BlockType.enhancedPacket:
            try readWhole(length: length, minimum: BlockType.packetMinimumBytes, left: left, order: order)
            var cursor = body(order: order)
            return try .packet(BlockParser.packet(&cursor, interfaceCount: interfaces.count))
        case BlockType.simplePacket:
            try readWhole(length: length, minimum: BlockType.simplePacketMinimumBytes, left: left, order: order)
            var cursor = body(order: order)
            return try .packet(BlockParser.simplePacket(&cursor, firstInterface: interfaces.first))
        case BlockType.obsoletePacket:
            // Refused before it is read when the enhanced packet it is written back as would be over the limit.
            let minimum = BlockType.packetMinimumBytes
            let most = BlockType.obsoletePacketMostBytes
            try readWhole(length: length, minimum: minimum, most: most, left: left, order: order)
            var cursor = body(order: order)
            return try .packet(BlockParser.obsoletePacket(&cursor, interfaceCount: interfaces.count))
        default:
            guard keptTypes.contains(type), !BlockType.isReservedForWriting(type) else {
                try skipWhole(length: length, left: left, order: order)
                report.skipped.count(type)
                let content = PcapngOtherBlock.Content.skipped(bodyLength: length - BlockType.minimumBytes)
                return .other(PcapngOtherBlock(blockType: type, content: content))
            }
            try readWhole(length: length, minimum: BlockType.minimumBytes, left: left, order: order)
            let kept = PcapngBytes(Array(body(order: order).rest))
            return .other(PcapngOtherBlock(blockType: type, content: .kept(kept), fromFile: true))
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
    /// Reads a section header, whose type has been read and whose length is `lengthWord` as the file holds it, and
    /// starts its section.
    private mutating func readSectionHeader(lengthWord: UInt32, left: Int) throws(PcapngReadError) -> PcapngBlock {
        // `left` is at least a whole empty block, so the magic is there to read.
        guard let newOrder = try PcapngByteOrder(magicWord: source.readWord()) else { throw .badByteOrderMagic }
        try endSection()
        let length = Int(newOrder.number(ofWord: lengthWord))
        try readWhole(length: length, minimum: BlockType.sectionMinimumBytes, left: left, order: newOrder)
        var cursor = body(order: newOrder)
        let major = try cursor.uint16()
        let minor = try cursor.uint16()
        let stated = try cursor.uint64()
        order = newOrder
        interfaces.removeAll(keepingCapacity: true)
        sectionBytes = 0
        statedSectionLength = nil
        // The specification asks readers to take 1.2 as 1.0, and to skip a section of a version they cannot read. Its
        // stated length is not trusted: a length that lies could hide a real section, or land inside a packet's data.
        guard major == 1, minor == 0 || minor == 2 else {
            mode = .walking
            report.unreadableSections += 1
            report.unreadableSectionBytes += length
            let content = PcapngOtherBlock.Content.inUnreadableSection(bodyLength: length - BlockType.minimumBytes)
            return .other(PcapngOtherBlock(blockType: BlockType.sectionHeader, content: content))
        }
        mode = .readable
        // All ones is -1, a length not stated. Any other negative length is no length.
        if stated != UInt64.max {
            guard stated < 1 << 63 else { throw .sectionLengthDisagrees }
            statedSectionLength = stated
        }
        return try .section(BlockParser.section(&cursor))
    }

    /// Checks a block's length, then reads what is left of the block into `buffer` and checks the length at its end.
    private mutating func readWhole(
        length: Int,
        minimum: Int,
        most: Int = PcapngLimits.blockBytes,
        left: Int,
        order: PcapngByteOrder
    ) throws(PcapngReadError) {
        try Self.check(length, minimum: minimum, left: left)
        guard length <= most else { throw .blockTooLarge }
        // Every minimum is over the bytes read already: the type and length, and a section header's magic.
        let rest = length - (source.position - blockStart)
        buffer.removeAll(keepingCapacity: true)
        if buffer.capacity < rest {
            // The old memory goes first, so that growing never holds two buffers.
            buffer = []
            buffer.reserveCapacity(rest)
        }
        try source.read(rest, appendingTo: &buffer)
        guard Int(order.load(buffer, at: rest - BlockType.trailerBytes, width: 4)) == length else {
            throw .lengthsDisagree
        }
    }

    /// Checks a block's length, then passes over its body unread and checks the length at its end.
    private mutating func skipWhole(length: Int, left: Int, order: PcapngByteOrder) throws(PcapngReadError) {
        try Self.check(length, minimum: BlockType.minimumBytes, left: left)
        try source.skip(length - BlockType.minimumBytes)
        let closing = try source.readWord()
        guard Int(order.number(ofWord: closing)) == length else { throw .lengthsDisagree }
    }

    /// Refuses a block length below the type's fixed fields, not a multiple of four, or past what is left.
    private static func check(_ length: Int, minimum: Int, left: Int) throws(PcapngReadError) {
        guard length >= minimum else { throw .blockTooShort }
        guard length % 4 == 0 else { throw .lengthNotMultipleOfFour }
        guard length <= left else { throw .lengthPastEnd }
    }

    /// A cursor over the block in `buffer`, up to its closing length.
    private func body(order: PcapngByteOrder) -> BlockCursor {
        let end = buffer.count - BlockType.trailerBytes
        let room = PcapngLimits.blockBytes - (source.position - blockStart)
        return BlockCursor(buffer, from: 0, to: end, order: order, whenShort: .blockTooShort, room: room)
    }

    /// Refuses the section that ends here if its header stated a length it does not have.
    private func endSection() throws(PcapngReadError) {
        if let statedSectionLength, sectionBytes != statedSectionLength {
            throw .sectionLengthDisagrees
        }
    }
}
