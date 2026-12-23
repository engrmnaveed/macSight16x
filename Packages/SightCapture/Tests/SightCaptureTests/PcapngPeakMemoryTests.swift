// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightCapture
import Testing

/// The most memory one read takes, with what a block's handling takes and gives back between two reads of the file.
///
/// `PcapngMemoryBoundTests` looks at the heap when the reader asks for bytes and between blocks, so it cannot see a
/// buffer that comes and goes in between. The system keeps the peak of a whole process's footprint, which misses
/// nothing. It also counts what the allocator has not given back yet, and now and then that is a megabyte and a half
/// more. So each read has a process of its own, and the least of them counts: the allocator's delay is not in every
/// one, and memory the reader really needs is.
struct PcapngPeakMemoryTests {
    typealias WorstFile = PcapngMemoryBoundTests.WorstFile

    /// How many processes may read a file before the test fails. One is under the ceiling in most runs.
    static let attempts = 10

    /// Room for what the peak has besides the reader's buffers and the block: the process's own small needs, and pages
    /// the allocator has not given back. Options are many small blocks of many sizes, and the allocator takes pages for
    /// each size, more of them in an ordinary process than in one whose heap it counts exactly (`heapInUse`).
    static func otherBytes(for file: WorstFile) -> Int {
        file.holdsOnlyData ? 196_608 : 327_680
    }

    /// The reader's buffers, of which the block's is as long as the file's longest block, and that block, by the bounds
    /// the other memory tests hold them to; and `otherBytes`.
    ///
    /// For packets that each grow past the one before, the file on which the reader gives back its buffer and takes a
    /// larger one for every block, that is 2,662,048 bytes. A read in a debug build took 2,539,568 in an ordinary
    /// process, and 2,506,776 in one whose heap is counted exactly.
    static func ceiling(for file: WorstFile, longestBlock: Int) -> Int {
        let page = PcapngLimits.allocationRounding
        let blockBuffer = (longestBlock + page - 1) / page * page
        let block = file.holdsOnlyData ? longestBlock : PcapngMemoryBoundTests.mostHeld(byBlockOf: longestBlock)
        let buffers = PcapngLimits.readerBufferBytes - PcapngLimits.blockBytes + blockBuffer
        return buffers + block + otherBytes(for: file)
    }

    @Test(arguments: PcapngMemoryBoundTests.worstFiles)
    func `at its peak a read holds one buffer and one copy of the block`(_ file: WorstFile) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-capture-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "worst.pcapng").path(percentEncoded: false)
        let output = folder.appending(path: "growth.txt").path(percentEncoded: false)
        try Data(file.bytes).write(to: URL(filePath: input))
        let longestBlock = try Self.longestBlock(of: file)
        let ceiling = Self.ceiling(for: file, longestBlock: longestBlock)

        var growths: [Int] = []
        while growths.count < Self.attempts, growths.allSatisfy({ $0 > ceiling }) {
            await #expect(processExitsWith: .success) { [input = input as String, output = output as String] in
                let start = PcapngCostTests.footprint()
                var reader = try PcapngReader(
                    fileHandle: FileHandle(forReadingFrom: URL(filePath: input)),
                    keepingBodiesOf: [PcapngMemoryBoundTests.keptType]
                )
                while try reader.next() != nil {}
                let growth = PcapngCostTests.footprint().peak - start.peak
                try Data("\(growth)".utf8).write(to: URL(filePath: output))
            }
            try growths.append(#require(Int(String(contentsOfFile: output, encoding: .utf8))))
            try FileManager.default.removeItem(atPath: output)
        }
        let least = try #require(growths.min())
        print("\(file.name): a peak of \(least) bytes, at most \(ceiling)")
        #expect(least <= ceiling, "the peaks of \(growths.count) reads, each in its own process: \(growths)")
        // The buffer and the block are both there at once, so a smaller figure would mean nothing was measured.
        #expect(least > 2 * longestBlock)
    }

    static func longestBlock(of file: WorstFile) throws -> Int {
        var reader = PcapngReader(bytes: file.bytes, keepingBodiesOf: [PcapngMemoryBoundTests.keptType])
        var longest = 0
        var start = reader.offset
        while try reader.next() != nil {
            longest = max(longest, reader.offset - start)
            start = reader.offset
        }
        return longest
    }
}
