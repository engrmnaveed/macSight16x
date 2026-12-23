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
/// finds and little more, each time the reader asks for bytes, while a block is held, and once it is let go. What comes
/// and goes between two of those moments is held by `PcapngPeakMemoryTests`.
struct PcapngMemoryBoundTests {
    /// A file that is bad for memory. It prints its name and not its bytes.
    struct WorstFile: Sendable, CustomTestStringConvertible {
        let name: String
        let bytes: [UInt8]
        /// Whether its large blocks have no options, so that a block takes little more than its own length.
        var holdsOnlyData = false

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
        let leftOut = (0 ..< PcapngLimits.optionsPerBlock - 1).flatMap { _ in Raw.option(OptionCode.Packet.queue, [1]) }
        let small = Raw.header + Raw.interface(options: options(OptionCode.Interface.ipv4Address, 8))
            + Raw.interface(options: options(OptionCode.Interface.ipv6Address, 17))
            + Raw.packet(options: options(OptionCode.comment, 1))
            + Raw.packet(options: options(OptionCode.customBinary, 5))
            + Raw.packet(options: options(OptionCode.Packet.hash, 2)) + Raw.packet(options: options(0x8001, 1))
            + Raw.obsoletePacket(options: leftOut)
        let kept = Raw.header + Raw.block(keptType, [UInt8](repeating: 3, count: PcapngLimits.blockBytes - 12))
        let growing = Raw.headerAndInterface
            + [UInt8]((1 ... 16).map { Raw.packet(data: [UInt8](repeating: 1, count: $0 * 65000)) }.joined())
        let older = Raw.headerAndInterface
            + Raw.simplePacket(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 16))
            + Raw.obsoletePacket(data: [UInt8](repeating: 1, count: PcapngLimits.blockBytes - 48))
        return [
            WorstFile(name: "largest packets", bytes: largest, holdsOnlyData: true),
            WorstFile(name: "hostile text", bytes: text),
            WorstFile(name: "most interfaces", bytes: interfaces),
            WorstFile(name: "smallest options", bytes: small),
            WorstFile(name: "a kept body", bytes: kept, holdsOnlyData: true),
            WorstFile(name: "growing packets", bytes: growing, holdsOnlyData: true),
            WorstFile(name: "simple and obsolete packets", bytes: older, holdsOnlyData: true),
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

    /// How many readers read a file side by side, a block at a time.
    ///
    /// In an ordinary process the allocator's count of the heap is not exact (`heapInUse`). What it is out by grows
    /// far less than the readers do. So these share one room for it, and memory each of them holds that the walk does
    /// not count shows sixteen times.
    static let readers = 16

    /// How many processes may read a file before the test fails. What the count is out by differs from process to
    /// process, and memory a reader holds is in every one, so the least of them counts.
    static let attempts = 10

    /// Room for what the allocator's count is out by. That was up to 180,000 bytes on the first read of a file in a
    /// process. On the second, which is the one that counts, it was under 1,000 in about 35 runs and about 16 KiB in
    /// one.
    static let countError = 131_072

    /// Room for the small fixed parts of one reader the walk does not see, such as the box that holds its source, and
    /// for its place and its block's in the test's own lists: about 500 bytes measured.
    static let fixedParts = 1024

    /// The most the count may differ from the walk, for all the readers together. For one reader it is 9,216 bytes.
    static let room = countError + readers * fixedParts

    @Test(arguments: worstFiles)
    func `the heap grows by what the walk counts, when the reader asks for bytes and after each block`(
        _ file: WorstFile
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-capture-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "worst.pcapng").path(percentEncoded: false)
        let output = folder.appending(path: "growth.json").path(percentEncoded: false)
        try Data(file.bytes).write(to: URL(filePath: input))

        var growths: [Growth] = []
        while growths.count < Self.attempts, growths.allSatisfy({ $0.farthest > Self.room }) {
            // The allocator counts for the whole process, so this one runs nothing else.
            await #expect(processExitsWith: .success) { [input = input as String, output = output as String] in
                // The first read does not count: it leaves what the runtime makes once and keeps, and most of what the
                // allocator's count is out by. `PcapngPeakMemoryTests` sees what a first read leaves.
                let handle = try FileHandle(forReadingFrom: URL(filePath: input))
                _ = try Self.growth(reading: handle)
                let growth = try Self.growth(reading: handle)
                try JSONEncoder().encode(growth).write(to: URL(filePath: output))
            }
            try growths.append(JSONDecoder().decode(Growth.self, from: Data(contentsOf: URL(filePath: output))))
            try FileManager.default.removeItem(atPath: output)
        }
        let distances = growths.map(\.farthest)
        let least = try #require(distances.min())
        print("\(file.name): heap and walk \(distances) bytes apart, one for each process, at most \(Self.room)")
        #expect(least <= Self.room, "the reads of \(growths.count) processes: \(growths)")
    }

    /// How the heap grew while `readers` readers read a file.
    struct Growth: Codable {
        /// The most the first reader took at the moments it had just been given bytes: the growth less what the walk
        /// counts for the others. While a reader parses a block it asks for none. Only one reader asks at a time, so
        /// what it holds just then shows once, and up to about 140 KiB of it passes.
        var during = 0
        /// The largest difference from what the walk counts for all of them, while each holds a block.
        var holdingUncounted = 0
        /// The largest difference from what the walk counts for all of them, once the blocks are let go.
        var afterUncounted = 0
        /// What is left once the readers are let go.
        var left = 0

        /// How far the count was from the walk, or above what a reader may take while it asks, whichever is more.
        var farthest: Int {
            max(during - PcapngLimits.readerBufferBytes, abs(holdingUncounted), abs(afterUncounted), abs(left))
        }
    }

    static func growth(reading handle: FileHandle) throws -> Growth {
        var growth = Growth()
        let samples = HeapSamples()
        let before = heapInUse()
        do {
            var first = try PcapngReader(
                source: SampledSource(inner: FileSource(handle: handle), samples: samples),
                keepingBodiesOf: [keptType]
            )
            var others = try (1 ..< readers).map { _ in
                try PcapngReader(source: FileSource(handle: handle), keepingBodiesOf: [keptType])
            }
            // Every reader has read the same blocks of the same file, so one walk stands for each of them.
            var held = HeapWalk(first).bytes
            var number = 0
            var isDone = false
            while !isDone {
                number += 1
                samples.reset()
                do {
                    let block = try first.next()
                    growth.during = max(growth.during, samples.most - before - others.count * held)
                    let blocks = try others.indices.map { try others[$0].next() }
                    guard isLookedAt(block, number: number) else { continue }
                    let holding = heapInUse() - before
                    held = HeapWalk(first).bytes
                    let walked = readers * (held + HeapWalk(block as Any).bytes)
                    growth.holdingUncounted = farther(growth.holdingUncounted, holding - walked)
                    isDone = withExtendedLifetime(blocks) { block == nil }
                }
                growth.afterUncounted = farther(growth.afterUncounted, heapInUse() - before - readers * held)
            }
        }
        growth.left = heapInUse() - before
        return growth
    }

    /// Whether the heap is compared with the walk at this block. The file of the most interfaces has 8,192 alike, and
    /// the walk is most of what this test costs, so past the first 32 blocks one interface in sixteen is enough.
    /// Memory that builds up from block to block shows at the next.
    static func isLookedAt(_ block: PcapngBlock?, number: Int) -> Bool {
        guard case .interface = block else { return true }
        return number <= 32 || number.isMultiple(of: 16)
    }

    /// Whichever of the two is farther from zero.
    static func farther(_ first: Int, _ second: Int) -> Int {
        abs(second) > abs(first) ? second : first
    }
}

/// The most the heap has held, since the last reset, when a sampled source was asked for something.
///
/// `@unchecked Sendable` is safe here because the one source that holds it is used by the one thread of its test.
final class HeapSamples: @unchecked Sendable {
    private(set) var most = 0

    func take() {
        most = max(most, heapInUse())
    }

    func reset() {
        most = 0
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
