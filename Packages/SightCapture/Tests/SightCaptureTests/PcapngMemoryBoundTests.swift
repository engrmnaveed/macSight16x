// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import Testing

/// What the reader holds: its own buffers within `PcapngLimits.readerBufferBytes`, and each block it returns within
/// what the block's own length allows.
///
/// It is shown twice, on the files that are worst for memory. First by construction: every property the reader and the
/// blocks store is walked and counted, and one the walk cannot count fails (`HeapWalk`), so no buffer can be left
/// out. Then against the allocator's own count, in a process that does nothing else: the heap grows by what the walk
/// finds and no more, each time the reader asks for bytes, while a block is held, and once it is let go. What comes
/// and goes between two of those moments is held by `PcapngPeakMemoryTests`.
struct PcapngMemoryBoundTests {
    /// A file that is bad for memory. It prints its name and not its bytes.
    struct WorstFile: Sendable, CustomTestStringConvertible {
        let name: String
        let bytes: [UInt8]

        var testDescription: String {
            name
        }
    }

    /// A type the reader is asked to keep the bodies of.
    static let keptType: UInt32 = 0x0000_0BAD

    /// Packets of the largest size; blocks full of text that is not UTF-8; sections with as many interfaces as they
    /// may have, each with a long name, then a packet of the largest size; blocks of as many options as they may have,
    /// each as small as it can be and still take memory; a kept body of the largest size; packets that each grow past
    /// the one before; and the largest simple and obsolete packets.
    static let worstFiles: [WorstFile] = {
        let largestPacket = Raw.packet(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 32))
        let largest = Raw.headerAndInterface + (0 ..< 3).flatMap { _ in largestPacket }
        let comment = Raw.option(1, [UInt8](repeating: 0xFF, count: 2040))
        let text = Raw.headerAndInterface
            + (0 ..< 3)
            .flatMap { _ in Raw.packet(options: (0 ..< PcapngLimits.optionsPerBlock).flatMap { _ in comment }) }
        let name = Raw.option(2, [UInt8](repeating: 0x61, count: 200))
        let section = Raw.header + [UInt8]((0 ..< PcapngLimits.interfacesPerSection)
            .map { _ in Raw.interface(options: name) }.joined())
        let interfaces = section + largestPacket + section + largestPacket
        func options(_ code: UInt16, _ count: Int) -> [UInt8] {
            (0 ..< PcapngLimits.optionsPerBlock).flatMap { _ in Raw.option(code, [UInt8](repeating: 7, count: count)) }
        }
        let small = Raw.header + Raw.interface(options: options(OptionCode.Interface.ipv4Address, 8))
            + Raw.interface(options: options(OptionCode.Interface.ipv6Address, 17))
            + Raw.packet(options: options(OptionCode.comment, 1))
            + Raw.packet(options: options(OptionCode.customBinary, 5))
            + Raw.packet(options: options(OptionCode.Packet.hash, 2)) + Raw.packet(options: options(0x8001, 1))
        let kept = Raw.header + Raw.block(keptType, [UInt8](repeating: 3, count: PcapngLimits.blockBytes - 12))
        let growing = Raw.headerAndInterface
            + [UInt8]((1 ... 16).map { Raw.packet(data: [UInt8](repeating: 1, count: $0 * 65000)) }.joined())
        let leftOut = (0 ..< PcapngLimits.optionsPerBlock - 1).flatMap { _ in Raw.option(OptionCode.Packet.queue, [1]) }
        let older = Raw.headerAndInterface
            + Raw.simplePacket(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 16))
            + Raw.obsoletePacket(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 48))
            + Raw.obsoletePacket(options: leftOut)
        return [
            WorstFile(name: "largest packets", bytes: largest),
            WorstFile(name: "hostile text", bytes: text),
            WorstFile(name: "most interfaces", bytes: interfaces),
            WorstFile(name: "smallest options", bytes: small),
            WorstFile(name: "a kept body", bytes: kept),
            WorstFile(name: "growing packets", bytes: growing),
            WorstFile(name: "simple and obsolete packets", bytes: older),
        ]
    }()

    /// The most memory one block of `length` bytes may take from the allocator: its values' bytes, which it rounds up
    /// by at most a quarter, and 256 bytes for each option a block may have: the option's place in its list, which
    /// may have twice the room it needs, and its value's header.
    static func mostHeld(byBlockOf length: Int) -> Int {
        length + length / 4 + 256 * PcapngLimits.optionsPerBlock
    }

    @Test(arguments: worstFiles)
    func `every property the reader and its blocks store is counted, and stays within its bound`(
        _ file: WorstFile
    ) throws {
        try FileSourceTests.withTemporaryFolder { folder in
            let url = folder.appending(path: "worst.pcapng")
            try Data(file.bytes).write(to: url)
            let handle = try FileHandle(forReadingFrom: url)
            var reader = try PcapngReader(fileHandle: handle, keepingBodiesOf: [Self.keptType])
            var mostBuffers = 0
            var mostBlock = 0
            var blocks = 0
            var start = reader.offset
            while let block = try reader.next() {
                let length = reader.offset - start
                start = reader.offset
                blocks += 1
                let own = HeapWalk(reader)
                let held = HeapWalk(block)
                mostBuffers = max(mostBuffers, own.arrayBytes)
                mostBlock = max(mostBlock, held.bytes)
                try #require(own.unknown.isEmpty && held.unknown.isEmpty, "\(own.unknown + held.unknown)")
                try #require(held.contentBytes <= length, "block \(blocks)")
                try #require(held.bytes <= Self.mostHeld(byBlockOf: length), "block \(blocks)")
            }
            print("\(file.name): \(blocks) blocks; buffers at most \(mostBuffers) bytes, a block at most \(mostBlock)")
            #expect(mostBuffers <= PcapngLimits.readerBufferBytes)
            #expect(blocks > 1)
        }
    }

    /// Room for the small fixed parts the walk does not see, such as the box that holds the source: 128 bytes measured,
    /// 208 at most.
    static let fixedParts = 1024

    @Test func `the heap grows by what the walk counts, when the reader asks for bytes and after each block`() async {
        // The allocator counts for the whole process, so this one runs nothing else.
        await #expect(processExitsWith: .success) {
            // One file with every kind of block and option is read first, so that what the runtime makes once and
            // keeps is there before the count.
            let every = try PcapngWriter.bytes(of: Fixture.blocks(.littleEndian))
            for file in [WorstFile(name: "", bytes: every)] + Self.worstFiles {
                try FileSourceTests.withTemporaryFolder { folder in
                    let url = folder.appending(path: "worst.pcapng")
                    try Data(file.bytes).write(to: url)
                    let handle = try FileHandle(forReadingFrom: url)
                    let growth = try Self.growth(reading: handle)
                    guard !file.name.isEmpty else { return }
                    #expect(
                        growth.during <= PcapngLimits.readerBufferBytes + Self.fixedParts,
                        "\(file.name): \(growth)"
                    )
                    #expect(abs(growth.holdingUncounted) <= Self.fixedParts, "\(file.name): \(growth)")
                    #expect(abs(growth.afterUncounted) <= Self.fixedParts, "\(file.name): \(growth)")
                    #expect(abs(growth.left) <= Self.fixedParts, "\(file.name): \(growth)")
                }
            }
        }
    }

    /// How the heap grew over one read of a file.
    struct Growth {
        /// The most above the start at the moments the reader had just been given bytes. While it parses a block it
        /// asks for none.
        var during = 0
        /// The largest difference from what the walk counts, while a block is held.
        var holdingUncounted = 0
        /// The largest difference from what the walk counts, once the block is let go.
        var afterUncounted = 0
        /// What is left once the reader is let go.
        var left = 0
    }

    static func growth(reading handle: FileHandle) throws -> Growth {
        var growth = Growth()
        let samples = HeapSamples()
        let before = heapInUse()
        do {
            var reader = try PcapngReader(
                source: SampledSource(inner: FileSource(handle: handle), samples: samples),
                keepingBodiesOf: [keptType]
            )
            var isDone = false
            while !isDone {
                var counted = 0
                do {
                    let block = try reader.next()
                    let holding = heapInUse() - before
                    let walk = HeapWalk(reader).bytes + HeapWalk(block as Any).bytes
                    counted = holding - walk
                    isDone = block == nil
                }
                growth.holdingUncounted = farther(growth.holdingUncounted, counted)
                let after = heapInUse() - before
                growth.afterUncounted = farther(growth.afterUncounted, after - HeapWalk(reader).bytes)
            }
        }
        growth.during = samples.most - before
        growth.left = heapInUse() - before
        return growth
    }

    /// Whichever of the two is farther from zero.
    static func farther(_ first: Int, _ second: Int) -> Int {
        abs(second) > abs(first) ? second : first
    }
}

/// The most the heap has held when a sampled source was asked for something.
///
/// `@unchecked Sendable` is safe here because the one source that holds it is used by the one thread of its test.
final class HeapSamples: @unchecked Sendable {
    private(set) var most = 0

    func take() {
        most = max(most, heapInUse())
    }
}

/// A file source that looks at the heap after every call the reader makes, and so not while a block is parsed.
struct SampledSource: ByteSource {
    private var inner: FileSource
    private let samples: HeapSamples

    init(inner: FileSource, samples: HeapSamples) {
        self.inner = inner
        self.samples = samples
    }

    var remaining: Int {
        inner.remaining
    }

    var position: Int {
        inner.position
    }

    mutating func read(_ count: Int, appendingTo buffer: inout [UInt8]) throws(PcapngReadError) {
        defer { samples.take() }
        try inner.read(count, appendingTo: &buffer)
    }

    mutating func readWord() throws(PcapngReadError) -> UInt32 {
        defer { samples.take() }
        return try inner.readWord()
    }

    mutating func skip(_ count: Int) throws(PcapngReadError) {
        defer { samples.take() }
        try inner.skip(count)
    }

    mutating func clear(from offset: Int, count: Int?) {
        inner.clear(from: offset, count: count)
        samples.take()
    }

    mutating func clearAll() {
        inner.clearAll()
        samples.take()
    }
}
