// SPDX-License-Identifier: Apache-2.0

/// A handling-time histogram of fixed size: 64 counts held inline, by powers of two of nanoseconds. Recording a value
/// allocates nothing and takes a handful of instructions, so it can sit in the handler.
struct Log2Histogram: Sendable, Equatable {
    static let bucketCount = 64

    private(set) var counts = InlineArray<64, UInt64>(repeating: 0)
    /// How many values were recorded.
    private(set) var recorded: UInt64 = 0
    private(set) var sum: UInt64 = 0
    private(set) var largest: UInt64 = 0

    /// The bucket a value falls in: 0 for zero, `n` for 2^(n-1) up to 2^n - 1, and the last for everything above.
    static func bucket(of value: UInt64) -> Int {
        value == 0 ? 0 : min(bucketCount - 1, UInt64.bitWidth - value.leadingZeroBitCount)
    }

    /// The largest value a bucket holds.
    static func upperBound(of bucket: Int) -> UInt64 {
        bucket >= bucketCount - 1 ? UInt64.max : (UInt64(1) << UInt64(bucket)) - 1
    }

    mutating func record(_ value: UInt64) {
        counts[Self.bucket(of: value)] &+= 1
        recorded &+= 1
        sum &+= value
        largest = max(largest, value)
    }

    /// The top of the bucket that holds the given quantile (0 to 1), or zero when nothing was recorded.
    func quantile(_ fraction: Double) -> UInt64 {
        guard recorded != 0 else {
            return 0
        }
        let wanted = max(1, UInt64((Double(recorded) * min(max(fraction, 0), 1)).rounded(.up)))
        var seen: UInt64 = 0
        for bucket in 0 ..< Self.bucketCount {
            seen &+= counts[bucket]
            if seen >= wanted {
                return min(Self.upperBound(of: bucket), largest)
            }
        }
        return largest
    }

    static func == (lhs: Log2Histogram, rhs: Log2Histogram) -> Bool {
        lhs.recorded == rhs.recorded && lhs.sum == rhs.sum && lhs.largest == rhs.largest
            && (0 ..< bucketCount).allSatisfy { lhs.counts[$0] == rhs.counts[$0] }
    }

    /// The histogram as a report holds it. Allocates; never called in the handler.
    var record: HistogramRecord {
        var buckets: [UInt64] = []
        buckets.reserveCapacity(Self.bucketCount)
        for bucket in 0 ..< Self.bucketCount {
            buckets.append(counts[bucket])
        }
        return HistogramRecord(
            count: recorded,
            sumNs: sum,
            maxNs: largest,
            p50Ns: quantile(0.5),
            p90Ns: quantile(0.9),
            p99Ns: quantile(0.99),
            p999Ns: quantile(0.999),
            log2Counts: buckets
        )
    }
}

/// A handling-time histogram in a report: counts by powers of two of nanoseconds, and a few quantiles read from them.
struct HistogramRecord: ReportRecord {
    var count: UInt64 = 0
    var sumNs: UInt64 = 0
    var maxNs: UInt64 = 0
    /// Each quantile is the top of the power-of-two bucket it falls in: an upper bound, not an exact value.
    var p50Ns: UInt64 = 0
    var p90Ns: UInt64 = 0
    var p99Ns: UInt64 = 0
    var p999Ns: UInt64 = 0
    /// Bucket 0 holds zero; bucket `n` holds values from 2^(n-1) to 2^n - 1; the last holds everything above.
    var log2Counts: [UInt64] = []
}
