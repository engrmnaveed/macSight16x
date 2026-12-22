// SPDX-License-Identifier: Apache-2.0

// The first-bytes mode (piece E2; rulings Dt2 and L7): what the first outbound chunk of a TCP flow to port 443, or to
// the lab's port, says from three of its bytes. Byte 0 says whether the chunk starts with a TLS handshake record
// (0x16); bytes 3 and 4, looked at only then, give the record's length. The reading is given the chunk's head and never
// the chunk (`ChunkHead`: its length and a copy of its first five bytes), so nothing past byte 4 can be read here;
// bytes 1 and 2 are in the head and are not looked at. No byte is kept, logged or sent: only the counts below leave
// this file, with the sums and largest values of the lengths. The head always holds five places, and the chunk's length
// is checked before a byte is taken from one, so no chunk of any length can make the reading trap.

/// What a flow's first outbound chunk says, from its length and at most three of its bytes.
struct FirstChunk: Sendable, Equatable {
    /// What the chunk's first byte says, and the record's length when the chunk holds it.
    enum Kind: Sendable, Equatable {
        /// The chunk has no byte.
        case empty
        /// Byte 0 is not 0x16: the chunk does not start with a TLS handshake record.
        case notHandshake
        /// Byte 0 is 0x16, but the chunk has fewer than five bytes, so the record's length is not in it.
        case handshakeHeaderCut
        /// Byte 0 is 0x16, and bytes 3 and 4 give the record's length, the bytes that follow its five-byte header.
        case handshake(recordLength: Int)
    }

    /// The type of a TLS handshake record, byte 0 of its header (RFC 8446, §5.1).
    static let handshakeType: UInt8 = 0x16
    /// The length of a TLS record's header: its type, its two version bytes, and its two length bytes.
    static let headerLength = 5

    /// The chunk's length in bytes.
    let length: Int
    let kind: Kind

    /// The facts of a chunk, from its head. Looks at byte 0, and at bytes 3 and 4 only when byte 0 is 0x16 and the
    /// chunk holds five bytes. The chunk's length is checked before each: a place of the head that the chunk had no
    /// byte for holds zero, which is not a byte of the chunk.
    static func of(_ head: ChunkHead) -> FirstChunk {
        let length = head.length
        guard length > 0 else {
            return FirstChunk(length: 0, kind: .empty)
        }
        guard head.bytes[0] == handshakeType else {
            return FirstChunk(length: length, kind: .notHandshake)
        }
        guard length >= headerLength else {
            return FirstChunk(length: length, kind: .handshakeHeaderCut)
        }
        let recordLength = Int(head.bytes[3]) << 8 | Int(head.bytes[4])
        return FirstChunk(length: length, kind: .handshake(recordLength: recordLength))
    }

    /// Whether byte 0 is 0x16, whatever the chunk's length.
    var isHandshake: Bool {
        switch kind {
        case .handshakeHeaderCut, .handshake: true
        case .empty, .notHandshake: false
        }
    }

    /// The record's length, when the chunk starts with a handshake record and holds its header.
    var recordLength: Int? {
        if case let .handshake(recordLength) = kind {
            return recordLength
        }
        return nil
    }

    /// Whether the chunk holds the whole first record: its header and every byte of the length the header gives.
    var holdsWholeRecord: Bool {
        guard let recordLength else {
            return false
        }
        return Self.headerLength + recordLength <= length
    }
}

/// A histogram of byte lengths, of fixed size: 24 counts held inline, by powers of two. Recording a length allocates
/// nothing, so it can sit under the lock the data callbacks take.
struct ByteLengthHistogram: Sendable {
    static let bucketCount = 24

    private(set) var counts = InlineArray<24, UInt64>(repeating: 0)
    /// How many lengths were recorded, their sum, and the largest.
    private(set) var recorded: UInt64 = 0
    private(set) var sum: UInt64 = 0
    private(set) var largest: UInt64 = 0

    /// The bucket a length falls in: 0 for zero, `n` for 2^(n-1) up to 2^n - 1, and the last for 2^22 (4 MiB) and
    /// everything above.
    static func bucket(of value: UInt64) -> Int {
        value == 0 ? 0 : min(bucketCount - 1, UInt64.bitWidth - value.leadingZeroBitCount)
    }

    /// The smallest length a bucket holds.
    static func lowerBound(of bucket: Int) -> UInt64 {
        bucket <= 0 ? 0 : UInt64(1) << UInt64(min(bucket, bucketCount - 1) - 1)
    }

    /// Records a length; a negative one counts as zero.
    mutating func record(_ length: Int) {
        let value = UInt64(clamping: length)
        counts[Self.bucket(of: value)] &+= 1
        recorded &+= 1
        sum &+= value
        largest = max(largest, value)
    }

    /// The histogram as a report holds it. Allocates; never called under the `state` lock.
    var report: ByteLengthRecord {
        var buckets: [UInt64] = []
        buckets.reserveCapacity(Self.bucketCount)
        for bucket in 0 ..< Self.bucketCount {
            buckets.append(counts[bucket])
        }
        return ByteLengthRecord(count: recorded, sumBytes: sum, maxBytes: largest, log2Counts: buckets)
    }
}

/// A histogram of byte lengths in a report.
struct ByteLengthRecord: ReportRecord {
    var count: UInt64 = 0
    var sumBytes: UInt64 = 0
    var maxBytes: UInt64 = 0
    /// Bucket 0 holds zero; bucket `n` holds lengths from 2^(n-1) to 2^n - 1; the last (23) holds 2^22 and above.
    var log2Counts: [UInt64] = []
}

/// The first-bytes mode's counts for the flows of one bucket.
struct FirstChunkCounts: Sendable {
    /// New flows watched for their first outbound chunk.
    var flowsWatched: UInt64 = 0
    /// First outbound chunks counted, one per watched flow at most.
    var firstChunks: UInt64 = 0
    var empty: UInt64 = 0
    /// Chunks whose byte 0 is 0x16, those too short to hold the record's length included.
    var handshakes: UInt64 = 0
    /// Of those, the chunks of fewer than five bytes, whose record's length is not known.
    var headerCut: UInt64 = 0
    /// Of the handshakes, the chunks that hold the whole first record.
    var wholeRecord: UInt64 = 0
    /// Every first chunk's length.
    var chunkLength = ByteLengthHistogram()
    /// The first record's length, for each handshake chunk that holds the record's header.
    var recordLength = ByteLengthHistogram()

    /// Counts one first chunk.
    mutating func add(_ chunk: FirstChunk) {
        firstChunks &+= 1
        chunkLength.record(chunk.length)
        switch chunk.kind {
        case .empty:
            empty &+= 1
        case .notHandshake:
            break
        case .handshakeHeaderCut:
            handshakes &+= 1
            headerCut &+= 1
        case let .handshake(length):
            handshakes &+= 1
            recordLength.record(length)
            wholeRecord &+= chunk.holdsWholeRecord ? 1 : 0
        }
    }

    /// The counts as a report holds them. Allocates.
    var report: FirstBytesRecord {
        FirstBytesRecord(
            flowsWatched: flowsWatched,
            firstChunks: firstChunks,
            empty: empty,
            handshakes: handshakes,
            headerCut: headerCut,
            wholeRecord: wholeRecord,
            chunkLength: chunkLength.report,
            recordLength: recordLength.report
        )
    }
}

/// The first-bytes mode's counts by the bucket the flow-time cache gave each flow, held inline so that the data
/// callbacks add to them without allocating: one slot per bucket, and the last for the flows whose bucket was not
/// known at flow time (`BucketTotals.slot`).
struct FirstChunkTotals: Sendable {
    private var slots = InlineArray<16, FirstChunkCounts>(repeating: FirstChunkCounts())

    /// Notes a new flow watched for its first outbound chunk.
    mutating func noteWatched(_ bucket: PathBucket?) {
        slots[BucketTotals.slot(bucket)].flowsWatched &+= 1
    }

    /// Counts a flow's first outbound chunk under its bucket.
    mutating func add(_ chunk: FirstChunk, bucket: PathBucket?) {
        slots[BucketTotals.slot(bucket)].add(chunk)
    }

    /// The counts of a bucket, or of the flows whose bucket was not known at flow time (`nil`).
    func counts(_ bucket: PathBucket?) -> FirstChunkCounts {
        slots[BucketTotals.slot(bucket)]
    }

    /// One record per bucket, in the order of `PathBucket.allCases`, then one for the flows whose bucket was not known
    /// at flow time. Allocates; never called under the `state` lock.
    var report: [FirstBytesRecord] {
        PathBucket.allCases.map { counts($0).report } + [counts(nil).report]
    }
}

/// The first-bytes mode's counts for one bucket, in a report: numbers only, never a byte of a chunk.
struct FirstBytesRecord: ReportRecord {
    var flowsWatched: UInt64 = 0
    var firstChunks: UInt64 = 0
    var empty: UInt64 = 0
    var handshakes: UInt64 = 0
    var headerCut: UInt64 = 0
    var wholeRecord: UInt64 = 0
    var chunkLength = ByteLengthRecord()
    var recordLength = ByteLengthRecord()
}
