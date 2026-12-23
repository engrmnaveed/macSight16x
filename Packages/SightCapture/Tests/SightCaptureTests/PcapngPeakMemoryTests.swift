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
    /// How many processes may read the file before the test fails. One is under the ceiling in most runs.
    static let attempts = 10

    /// Packets that each grow past the one before, from 65,000 bytes of data to 1,040,000: the file on which the reader
    /// gives back its buffer and takes a larger one for every block.
    static let file = PcapngMemoryBoundTests.worstFiles.filter { $0.name == "growing packets" }
    static let largestData = 16 * 65000

    /// The reader's buffers and the largest block, by the bounds the other memory tests hold them to: 2,856,520
    /// bytes. The least of five processes was 2,506,776 bytes in a debug build and 2,457,624 in a release build. With
    /// the old buffer still held while a larger one is taken it was 3,309,592 or more, and with a second copy of the
    /// block while it is parsed 3,506,200 or more. What adds less than about 350,000 bytes to the peak in a debug
    /// build, or 400,000 in a release build, would pass.
    static let ceiling = PcapngLimits.readerBufferBytes
        + PcapngMemoryBoundTests.mostHeld(byBlockOf: largestData + BlockType.packetMinimumBytes)

    @Test func `at its peak a read holds one buffer and one copy of the block`() async throws {
        let file = try #require(Self.file.first)
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-capture-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let input = folder.appending(path: "growing.pcapng").path(percentEncoded: false)
        let output = folder.appending(path: "growth.txt").path(percentEncoded: false)
        try Data(file.bytes).write(to: URL(filePath: input))

        var growths: [Int] = []
        while growths.count < Self.attempts, growths.allSatisfy({ $0 > Self.ceiling }) {
            await #expect(processExitsWith: .success) { [input = input as String, output = output as String] in
                let start = PcapngCostTests.footprint()
                var reader = try PcapngReader(fileHandle: FileHandle(forReadingFrom: URL(filePath: input)))
                while try reader.next() != nil {}
                let growth = PcapngCostTests.footprint().peak - start.peak
                try Data("\(growth)".utf8).write(to: URL(filePath: output))
            }
            try growths.append(#require(Int(String(contentsOfFile: output, encoding: .utf8))))
            try FileManager.default.removeItem(atPath: output)
        }
        let least = try #require(growths.min())
        #expect(least <= Self.ceiling, "the peaks of \(growths.count) reads, each in its own process: \(growths)")
        // The buffer and the packet's data are both there at once, so a smaller figure would mean nothing was measured.
        #expect(least > 2 * Self.largestData)
    }
}
