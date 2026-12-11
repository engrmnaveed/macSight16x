// SPDX-License-Identifier: Apache-2.0

/// A latency histogram of fixed size: 64 counts held inline, by powers of two of nanoseconds. Recording a value
/// allocates nothing and takes a handful of instructions, so it can sit in the hot path.
struct Log2Histogram: Sendable {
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
        if value > largest {
            largest = value
        }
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

    /// The histogram as a report holds it. Allocates; never called in the hot path.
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
