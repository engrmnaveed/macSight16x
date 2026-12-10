// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import SightCore
import Testing

/// The independent review's reproductions (pull request 64), each with the outcome the lead's rulings give it. Each
/// failed before the fix round.
struct ReviewReproductionTests {
    /// Finding 1: hundreds of comments of bytes that are not UTF-8 in one large packet.
    static let hostileComments: [UInt8] = {
        let comment = Raw.option(1, [UInt8](repeating: 0xFF, count: 2040))
        let options = (0 ..< PcapngLimits.optionsPerBlock).flatMap { _ in comment }
        return Raw.headerAndInterface + Raw.packet(options: options)
    }()

    @Test func `the values made from a block keep its bytes and are no larger than it`() {
        let read = readAll(Self.hostileComments)
        #expect(read.error == nil)
        guard case let .packet(packet) = read.blocks.last else {
            Issue.record("no packet")
            return
        }
        let kept = packet.comments.reduce(0) { $0 + $1.bytes.count }
        #expect(kept == PcapngLimits.optionsPerBlock * 2040)
        #expect(kept <= Self.hostileComments.count - Raw.headerAndInterface.count)
        // Each byte shows as a three-byte replacement character, so 1,365 of the 2,040 fit in the text.
        #expect(packet.comments.allSatisfy { $0.isMended && $0.isCut && $0.shown.count == 1365 })
    }

    @Test func `text of 5,000 bytes is refused for a new file, and read from a file is written back the same`() throws {
        let long = String(repeating: "a", count: 5000)
        #expect(throws: PcapngWriteError.textTooLong) { try PcapngText(ObservedString(long)) }
        let file = Raw.sectionHeader(options: Raw.option(1, Array(long.utf8)) + Raw.endOfOptions())
        let read = readAll(file)
        #expect(try PcapngWriter.bytes(of: read.blocks) == file)
        #expect(try readAll(PcapngWriter.bytes(of: read.blocks)).blocks == read.blocks)
    }

    /// The first review asked for a section of another version to be skipped by its stated length (ruling R4); the
    /// second review showed that a length that lies can hide data, and the ruling was withdrawn (H3).
    @Test func `an unreadable section is walked, and the length it states is not trusted`() {
        let bytes = Raw.sectionHeader(major: 2, sectionLength: 8) + [1, 2, 3, 4, 5, 6, 7, 8] + Raw.headerAndInterface
        let read = readAll(bytes)
        #expect(read.error == .unreadableSection)
        #expect(read.blocks.count == 1)
        #expect(read.report.unreadableSections == 1)
        #expect(read.report.unreadableSectionBytes == 28)
    }

    static let faithful: [(String, [UInt8])] = [
        (
            "an original length below the captured one",
            Raw.headerAndInterface + Raw.packet(data: [1, 2, 3, 4], originalLength: 2)
        ),
        (
            "a captured length above the snapshot length",
            Raw.header + Raw.interface(snapLength: 2) + Raw.packet(data: [1, 2, 3, 4])
        ),
        (
            "a speed with a transmit speed",
            Raw.header + Raw.interface(options: Raw.option(8, Raw.u64(1)) + Raw.option(16, Raw.u64(1)))
        ),
        (
            "equal transmit and receive speeds",
            Raw.header + Raw.interface(options: Raw.option(16, Raw.u64(9)) + Raw.option(17, Raw.u64(9)))
        ),
        (
            "a prefix over 128",
            Raw.header + Raw.interface(options: Raw.option(5, [UInt8](repeating: 0x20, count: 16) + [200]))
        ),
        ("an if_tzone of one byte", Raw.header + Raw.interface(options: Raw.option(10, [7]))),
        ("an empty if_filter", Raw.header + Raw.interface(options: Raw.option(11, []))),
        ("reserved flag bits", Raw.headerAndInterface + Raw.packet(options: Raw.option(2, Raw.u32(0x1000)))),
        ("text that is not UTF-8", Raw.sectionHeader(options: Raw.option(1, [0xFF, 0xFE]))),
        ("text after a zero byte", Raw.sectionHeader(options: Raw.option(1, [0x61, 0, 0x62]))),
        ("text over the limit", Raw.sectionHeader(options: Raw.option(1, [UInt8](repeating: 0x61, count: 5000)))),
    ]

    @Test(arguments: faithful)
    func `what the reader accepts, the writer writes back as it was`(_: String, file: [UInt8]) throws {
        let read = readAll(file)
        #expect(read.error == nil)
        let rewritten = try PcapngWriter.bytes(of: read.blocks)
        #expect(readAll(rewritten).blocks == read.blocks)
        // The files have no end-of-options marker; the writer adds one after any option list.
        #expect(rewritten.count == file.count || rewritten.count == file.count + 4)
        #expect(try MappedOptions(rewritten).values == MappedOptions(file).values)
    }

    @Test func `do-not-copy values read from a file are reported, marked, and not carried into a rewrite`() throws {
        let custom = Raw.option(19372, Raw.u32(32473) + Array("x".utf8)) + Raw.option(19373, Raw.u32(32473) + [1])
            + Raw.option(2988, Raw.u32(32473) + Array("y".utf8))
        let file = Raw.sectionHeader(options: custom) + Raw.block(BlockType.customNotCopyable, Raw.u32(32473))
            + Raw.block(BlockType.customCopyable, Raw.u32(32473))
        let read = readAll(file, keeping: Fixture.keptTypes)
        #expect(read.blocks.count == 3)
        guard case let .section(section) = read.blocks.first, case let .other(block) = read.blocks[1] else {
            Issue.record("wrong blocks")
            return
        }
        #expect(section.custom.map(\.isLeftOutOfRewrites) == [true, true, false])
        #expect(block.isLeftOutOfRewrites)

        let again = try readAll(PcapngWriter.bytes(of: read.blocks), keeping: Fixture.keptTypes)
        #expect(again.blocks.count == 2)
        guard case let .section(rewritten) = again.blocks.first, case let .other(copied) = again.blocks.last else {
            Issue.record("wrong blocks")
            return
        }
        #expect(rewritten.custom.map(\.isCopyable) == [true])
        #expect(copied.blockType == BlockType.customCopyable)
    }

    @Test func `a caller may make a do-not-copy value for a new file, and it is written`() throws {
        let option = PcapngCustomOption(enterpriseNumber: 32473, isCopyable: false, value: .binary([1]))
        let block = PcapngOtherBlock(blockType: BlockType.customNotCopyable, body: [0, 0, 0x7E, 0xD9])
        #expect(!option.isLeftOutOfRewrites && !block.isLeftOutOfRewrites)
        let blocks: [PcapngBlock] = [.section(PcapngSection(byteOrder: .littleEndian, custom: [option])), .other(block)]
        let read = try readAll(PcapngWriter.bytes(of: blocks), keeping: Fixture.keptTypes)
        #expect(read.blocks == Fixture.asRead(blocks))
        #expect(read.blocks.count == 2)
    }

    /// Finding 7: raw bytes and text print only their count.
    @Test func `bytes and text from a file do not print`() {
        let bytes = PcapngBytes([UInt8](repeating: 0x7B, count: 9))
        let text = PcapngText(bytes: PcapngBytes(Array("1231231231".utf8)))
        let packet = PcapngPacket(interfaceID: 0, timestamp: 0, originalLength: 9, data: bytes, comments: [text])
        let option = PcapngOption(code: 0x8000, value: bytes)
        let block = PcapngOtherBlock(blockType: 0x8000_0001, content: .kept(bytes))
        let values: [Any] = [packet, option, block, bytes, text]
        for value in values {
            var dumped = ""
            dump(value, to: &dumped)
            for shown in ["\(value)", String(describing: value), String(reflecting: value), dumped] {
                #expect(!shown.contains("123"), "\(shown)")
            }
        }
        #expect("\(bytes)" == "<9 bytes>")
        #expect("\(text)" == "<text of 10 bytes>")
    }
}

/// The option values of a little-endian file the writer made or a test built, found by walking its blocks.
struct MappedOptions {
    var values: [[UInt8]] = []

    init(_ bytes: [UInt8]) throws {
        let order = PcapngByteOrder.littleEndian
        var start = 0
        while start + 12 <= bytes.count {
            let type = UInt32(order.load(bytes, at: start, width: 4))
            let length = Int(order.load(bytes, at: start + 4, width: 4))
            guard length >= 12, start + length <= bytes.count else { return }
            var offset = switch type {
            case BlockType.sectionHeader: start + 24
            case BlockType.interfaceDescription: start + 16
            case BlockType.enhancedPacket: start + 28 + (Int(order.load(bytes, at: start + 20, width: 4)) + 3) / 4 * 4
            default: start + length
            }
            while offset + 4 <= start + length - 4 {
                let code = order.load(bytes, at: offset, width: 2)
                let size = Int(order.load(bytes, at: offset + 2, width: 2))
                if code == 0 {
                    break
                }
                values.append(Array(bytes[offset + 4 ..< min(offset + 4 + size, bytes.count)]))
                offset += 4 + (size + 3) / 4 * 4
            }
            start += length
        }
    }
}
