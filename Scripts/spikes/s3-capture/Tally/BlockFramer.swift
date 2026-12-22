// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// Cuts a pcapng stream from a pipe into runs of whole blocks, each of which `SightCapture`'s reader can read as a
/// file of its own.
///
/// That reader takes a regular file or bytes in memory, not a pipe. So each run starts with a section header, in the
/// stream's byte order and with no stated length, and one bare interface description for each interface the section has
/// described so far, and then holds the new blocks as they came. The framer reads a block's type and length and
/// nothing else; the reader checks everything again. What is held at once is bounded: at most one block of
/// `PcapngLimits.blockBytes` and one read of the pipe.
struct BlockFramer {
    /// Why the stream cannot be cut further.
    enum Refusal: String, ReportEnum, Error {
        case notPcapng, badByteOrder, unsupportedVersion, badLength, blockTooLarge, tooManyInterfaces
    }

    /// A run of whole blocks.
    struct Run {
        var bytes: [UInt8]
        /// How many blocks at its start only repeat what earlier runs held.
        var repeated: Int
        var order: PcapngByteOrder
        /// Whether its first new block is a section header.
        var startsSection: Bool
        /// The types of its new blocks, in order.
        var types: [UInt32]
    }

    /// The types the pcapng draft gives the blocks the framer or the tally looks at.
    enum BlockKind {
        static let section: UInt32 = 0x0A0D_0D0A
        static let interface: UInt32 = 1
        static let secrets: UInt32 = 10
    }

    /// A run is handed on once it is this long, or when no more whole blocks are held.
    static let runBytes = 262_144

    private var pending: [UInt8] = []
    private var start = 0
    private var order: PcapngByteOrder?
    private var interfaces = 0
    private(set) var refusal: Refusal?
    /// Blocks of decryption secrets, which are dropped here, unread. No capture of the spike should hold one.
    private(set) var secretsDropped: UInt64 = 0

    /// The bytes held and not yet handed on.
    var heldBytes: Int {
        pending.count - start
    }

    mutating func append(_ bytes: ArraySlice<UInt8>) {
        if start > 0 {
            pending.removeFirst(start)
            start = 0
        }
        pending += bytes
    }

    /// The next run of whole blocks, or nil when more bytes are needed or the stream was refused. The good blocks in
    /// front of one that is refused are still handed on.
    mutating func next() -> Run? {
        guard refusal == nil else {
            return nil
        }
        var run: Run?
        do throws(Refusal) {
            try cut(into: &run)
        } catch {
            refusal = error
        }
        return run
    }

    private mutating func cut(into run: inout Run?) throws(Refusal) {
        while run.map({ $0.bytes.count < Self.runBytes }) ?? true {
            guard let block = try wholeBlock() else {
                break
            }
            if block.type == BlockKind.section {
                // A section starts a run of its own, so that a run has one byte order.
                guard run == nil else {
                    break
                }
                order = block.order
                interfaces = 0
                run = Run(
                    bytes: Self.sectionHeader(block.order),
                    repeated: 0,
                    order: block.order,
                    startsSection: true,
                    types: [block.type]
                )
                start += block.length
                continue
            }
            guard block.type != BlockKind.interface || interfaces < PcapngLimits.interfacesPerSection else {
                throw .tooManyInterfaces
            }
            let bytes = pending[start ..< start + block.length]
            start += block.length
            if block.type == BlockKind.secrets {
                secretsDropped += 1
                continue
            }
            if run == nil {
                run = Run(
                    bytes: repeatedBlocks(block.order),
                    repeated: 1 + interfaces,
                    order: block.order,
                    startsSection: false,
                    types: []
                )
            }
            interfaces += block.type == BlockKind.interface ? 1 : 0
            run?.bytes += bytes
            run?.types.append(block.type)
        }
    }

    /// What the framer reads of a block.
    private struct Lead {
        var type: UInt32
        var length: Int
        var order: PcapngByteOrder
    }

    /// The block at the front, once all of it is held.
    private func wholeBlock() throws(Refusal) -> Lead? {
        let window = ByteWindow(pending[start...])
        guard let order = try byteOrder(of: window),
              let type = window.number(0, 4, order), let stated = window.number(4, 4, order)
        else {
            return nil
        }
        // A section header's type reads the same in both byte orders.
        let isSection = type == UInt64(BlockKind.section)
        guard stated >= (isSection ? 28 : 12), stated % 4 == 0 else { throw .badLength }
        guard stated <= UInt64(PcapngLimits.blockBytes) else { throw .blockTooLarge }
        let length = Int(stated)
        guard window.count >= length else {
            return nil
        }
        guard window.number(length - 4, 4, order) == stated else { throw .badLength }
        guard !isSection || Self.isKnownVersion(window, order) else { throw .unsupportedVersion }
        return Lead(type: UInt32(truncatingIfNeeded: type), length: length, order: order)
    }

    /// The byte order of the block at the front: a section header states its own, and every other block has its
    /// section's. Nil when more bytes are needed to say.
    private func byteOrder(of window: ByteWindow) throws(Refusal) -> PcapngByteOrder? {
        guard let type = window.big(0, 4) else {
            return nil
        }
        guard type == UInt64(BlockKind.section) else {
            guard let order else { throw .notPcapng }
            return order
        }
        switch window.big(8, 4) {
        case nil: return nil
        case 0x1A2B_3C4D: return .bigEndian
        case 0x4D3C_2B1A: return .littleEndian
        default: throw .badByteOrder
        }
    }

    /// Versions 1.0 and 1.2, which the draft says to read alike.
    private static func isKnownVersion(_ window: ByteWindow, _ order: PcapngByteOrder) -> Bool {
        let minor = window.number(14, 2, order)
        return window.number(12, 2, order) == 1 && (minor == 0 || minor == 2)
    }

    /// A section header with no options and no stated length: what the stream's own says about the Mac is not needed.
    private static func sectionHeader(_ order: PcapngByteOrder) -> [UInt8] {
        number(0x0A0D_0D0A, 4, order) + number(28, 4, order) + number(0x1A2B_3C4D, 4, order)
            + number(1, 2, order) + number(0, 2, order) + [UInt8](repeating: 0xFF, count: 8) + number(28, 4, order)
    }

    /// The section header, and one bare interface description for each interface so far: the reader only needs them
    /// to be there, and the tally keeps what each said.
    private func repeatedBlocks(_ order: PcapngByteOrder) -> [UInt8] {
        let interface = Self.number(1, 4, order) + Self.number(20, 4, order) + [UInt8](repeating: 0, count: 8)
            + Self.number(20, 4, order)
        var bytes = Self.sectionHeader(order)
        for _ in 0 ..< interfaces {
            bytes += interface
        }
        return bytes
    }

    private static func number(_ value: UInt64, _ width: Int, _ order: PcapngByteOrder) -> [UInt8] {
        let bytes = (0 ..< width).map { UInt8(truncatingIfNeeded: value >> UInt64($0 * 8)) }
        return order == .littleEndian ? bytes : bytes.reversed()
    }
}
