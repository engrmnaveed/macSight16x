// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// The first-bytes mode's reading of a chunk (piece E2), from its head: byte 0, and bytes 3 and 4 only behind it; never
/// a byte past 4; no chunk of any length or content traps. And the fixed histogram of lengths it counts into.
struct FirstChunkTests {
    /// A TLS handshake record's header: type 0x16, version 3.1, then the record's length.
    static func header(length: Int) -> [UInt8] {
        [0x16, 0x03, 0x01, UInt8(truncatingIfNeeded: length >> 8), UInt8(truncatingIfNeeded: length)]
    }

    /// A chunk, and what its facts must be.
    struct Row: Sendable {
        let bytes: [UInt8]
        let kind: FirstChunk.Kind
        let whole: Bool
    }

    static let table: [Row] = [
        Row(bytes: [], kind: .empty, whole: false),
        Row(bytes: [0x16], kind: .handshakeHeaderCut, whole: false),
        Row(bytes: [0x16, 0x03], kind: .handshakeHeaderCut, whole: false),
        Row(bytes: [0x16, 0x03, 0x01], kind: .handshakeHeaderCut, whole: false),
        Row(bytes: [0x16, 0x03, 0x01, 0x02], kind: .handshakeHeaderCut, whole: false),
        Row(bytes: [0x17], kind: .notHandshake, whole: false),
        Row(bytes: [0x00, 0x16, 0x16, 0x16, 0x16], kind: .notHandshake, whole: false),
        Row(bytes: Array("GET / HTTP/1.1\r\n".utf8), kind: .notHandshake, whole: false),
        Row(bytes: [0x15, 0x03, 0x03, 0x00, 0x02, 0x02, 0x28], kind: .notHandshake, whole: false),
        // A record of zero bytes: the header alone holds it.
        Row(bytes: header(length: 0), kind: .handshake(recordLength: 0), whole: true),
        // A record that fits exactly, one byte short, and with a byte to spare.
        Row(bytes: header(length: 3) + [1, 2, 3], kind: .handshake(recordLength: 3), whole: true),
        Row(bytes: header(length: 4) + [1, 2, 3], kind: .handshake(recordLength: 4), whole: false),
        Row(bytes: header(length: 2) + [1, 2, 3], kind: .handshake(recordLength: 2), whole: true),
        // A record longer than the chunk: a ClientHello split across chunks.
        Row(
            bytes: header(length: 512) + Array(repeating: 1, count: 100),
            kind: .handshake(recordLength: 512),
            whole: false
        ),
        // The largest length two bytes can say.
        Row(bytes: header(length: 0xFFFF), kind: .handshake(recordLength: 0xFFFF), whole: false),
        Row(bytes: [0x16, 0x03, 0x01, 0x01, 0x00], kind: .handshake(recordLength: 256), whole: false),
    ]

    @Test func `a chunk's facts come from its length, byte 0, and bytes 3 and 4 behind it`() {
        for row in Self.table {
            let facts = FirstChunk.of(Data(row.bytes))
            #expect(facts.length == row.bytes.count, "\(row.bytes)")
            #expect(facts.kind == row.kind, "\(row.bytes)")
            #expect(facts.holdsWholeRecord == row.whole, "\(row.bytes)")
            #expect(facts.isHandshake == (row.bytes.first == 0x16), "\(row.bytes)")
        }
    }

    @Test func `a whole record of the usual size fits, and a header that says more than the chunk holds does not`() {
        let hello = Self.header(length: 1500) + [UInt8](repeating: 7, count: 1500)
        #expect(FirstChunk.of(Data(hello)).holdsWholeRecord)
        #expect(FirstChunk.of(Data(hello.dropLast())).holdsWholeRecord == false)
        #expect(FirstChunk.of(Data(hello + [0x16, 0x03])).holdsWholeRecord)
        // A chunk larger than any peek the filter asks for reads the same three bytes.
        let large = FirstChunk.of(Data(repeating: 0x16, count: (1 << 20) + 1))
        #expect(large.kind == .handshake(recordLength: 0x1616))
        #expect(large.holdsWholeRecord)
    }

    @Test func `a slice is read from its own first byte, as a copy of it is`() {
        let bytes: [UInt8] = [0xAA, 0xBB, 0xCC] + Self.header(length: 2) + [9, 9] + [0xDD]
        let whole = Data(bytes)
        let slice = whole[3 ..< 10]
        #expect(slice.startIndex == 3)
        #expect(FirstChunk.of(slice) == FirstChunk.of(Data(Array(slice))))
        #expect(FirstChunk.of(slice).kind == .handshake(recordLength: 2))
        #expect(FirstChunk.of(slice).holdsWholeRecord)
        for end in 3 ..< 8 {
            #expect(FirstChunk.of(whole[3 ..< end]) == FirstChunk.of(Data(Array(whole[3 ..< end]))), "end \(end)")
        }
    }

    @Test(arguments: [UInt64(7), 11, 0xC0FFEE, 0x5EED_5EED])
    func `random chunks of every short length and some long ones never trap, and read no byte past 4`(seed: UInt64) {
        var generator = SeededGenerator(seed: seed)
        for _ in 0 ..< 5000 {
            let length = generator.next() % 4 == 0 ? Int(generator.next() % 2048) : Int(generator.next() % 12)
            var bytes = (0 ..< length).map { _ in UInt8(truncatingIfNeeded: generator.next()) }
            if !bytes.isEmpty, generator.next() % 2 == 0 {
                bytes[0] = FirstChunk.handshakeType
            }
            let facts = FirstChunk.of(Data(bytes))
            #expect(facts.length == length)
            // Any byte past 4 changed changes nothing.
            if length > 5 {
                var changed = bytes
                for index in 5 ..< length {
                    changed[index] = ~changed[index]
                }
                #expect(FirstChunk.of(Data(changed)) == facts)
            }
            // A slice that starts late reads the same as its copy.
            if length > 2 {
                let offset = Int(generator.next() % UInt64(length))
                let whole = Data(bytes)
                #expect(FirstChunk.of(whole[offset...]) == FirstChunk.of(Data(Array(bytes[offset...]))))
            }
        }
    }

    @Test func `bytes 1 and 2 change nothing, and bytes 3 and 4 only behind a handshake's byte 0`() {
        // Each byte but 0, 3 and 4 changed leaves the facts as they were.
        let base = Self.header(length: 9) + [UInt8](repeating: 0, count: 9)
        let facts = FirstChunk.of(Data(base))
        for index in [1, 2] + Array(5 ..< base.count) {
            var changed = base
            changed[index] ^= 0xFF
            #expect(FirstChunk.of(Data(changed)) == facts, "byte \(index)")
        }
        // Without 0x16 first, bytes 3 and 4 change nothing either.
        var other = base
        other[0] = 0x17
        let otherFacts = FirstChunk.of(Data(other))
        for index in 1 ..< other.count {
            var changed = other
            changed[index] ^= 0xFF
            #expect(FirstChunk.of(Data(changed)) == otherFacts, "byte \(index)")
        }
    }

    @Test func `the histogram of lengths puts each length in its power of two, and the largest in the last`() {
        let table: [(value: UInt64, bucket: Int)] = [
            (0, 0), (1, 1), (2, 2), (3, 2), (4, 3), (7, 3), (8, 4), (16383, 14), (16384, 15), (16389, 15),
            (65535, 16), (65536, 17), (1 << 21, 22), ((1 << 22) - 1, 22), (1 << 22, 23), (1 << 40, 23),
            (UInt64.max, 23),
        ]
        for row in table {
            #expect(ByteLengthHistogram.bucket(of: row.value) == row.bucket, "\(row.value)")
        }
        for bucket in 1 ..< ByteLengthHistogram.bucketCount {
            let low = ByteLengthHistogram.lowerBound(of: bucket)
            #expect(ByteLengthHistogram.bucket(of: low) == bucket, "bucket \(bucket)")
            #expect(ByteLengthHistogram.bucket(of: low - 1) == bucket - 1, "bucket \(bucket)")
        }
        #expect(ByteLengthHistogram.lowerBound(of: 0) == 0)
        var histogram = ByteLengthHistogram()
        for length in [0, 5, 5, 517, 16384, -3] {
            histogram.record(length)
        }
        let record = histogram.report
        #expect(record.count == 6)
        #expect(record.sumBytes == 0 + 5 + 5 + 517 + 16384)
        #expect(record.maxBytes == 16384)
        #expect(record.log2Counts.count == ByteLengthHistogram.bucketCount)
        #expect(record.log2Counts[0] == 2)
        #expect(record.log2Counts[3] == 2)
        #expect(record.log2Counts[10] == 1)
        #expect(record.log2Counts[15] == 1)
        #expect(record.log2Counts.reduce(0, +) == 6)
    }

    @Test func `a bucket's counts add each first chunk to the right counts`() {
        var counts = FirstChunkCounts()
        counts.add(FirstChunk.of(Data()))
        counts.add(FirstChunk.of(Data([0x47, 0x45, 0x54])))
        counts.add(FirstChunk.of(Data([0x16, 0x03])))
        counts.add(FirstChunk.of(Data(Self.header(length: 2) + [1, 2])))
        counts.add(FirstChunk.of(Data(Self.header(length: 300) + [1, 2])))
        #expect(counts.firstChunks == 5)
        #expect(counts.empty == 1)
        #expect(counts.handshakes == 3)
        #expect(counts.headerCut == 1)
        #expect(counts.wholeRecord == 1)
        #expect(counts.chunkLength.recorded == 5)
        #expect(counts.recordLength.recorded == 2)
        #expect(counts.recordLength.largest == 300)
        let record = counts.report
        #expect(record.handshakes == 3)
        #expect(record.recordLength.maxBytes == 300)
    }

    @Test func `the totals keep each bucket in its own slot, and report them in the order of the buckets`() {
        var totals = FirstChunkTotals()
        for bucket in PathBucket.allCases {
            for _ in 0 ... bucket.index {
                totals.noteWatched(bucket)
            }
        }
        totals.noteWatched(nil)
        totals.add(FirstChunk.of(Data([0x16])), bucket: .chrome)
        let report = totals.report
        #expect(report.count == PathBucket.allCases.count + 1)
        #expect(report.map(\.flowsWatched) == PathBucket.allCases.map { UInt64($0.index + 1) } + [1])
        #expect(report[PathBucket.chrome.index].headerCut == 1)
        #expect(totals.counts(.safari).firstChunks == 0)
    }
}
