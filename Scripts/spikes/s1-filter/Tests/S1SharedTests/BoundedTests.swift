// SPDX-License-Identifier: Apache-2.0

@testable import S1Shared
import Testing

/// The histogram and the batch: fixed in size, whatever is put in them.
struct BoundedTests {
    @Test(arguments: [
        (UInt64(0), 0), (1, 1), (2, 2), (3, 2), (4, 3), (1023, 10), (1024, 11), (UInt64(1) << 62, 63), (.max, 63),
    ] as [(UInt64, Int)])
    func `a value falls in the bucket of its power of two`(value: UInt64, bucket: Int) {
        #expect(Log2Histogram.bucket(of: value) == bucket)
        #expect(value <= Log2Histogram.upperBound(of: bucket))
    }

    @Test func `quantiles are read as the top of their bucket, and never above the largest value`() {
        var histogram = Log2Histogram()
        for value in 1 ... 1000 {
            histogram.record(UInt64(value))
        }
        #expect(histogram.recorded == 1000)
        #expect(histogram.largest == 1000)
        #expect(histogram.quantile(0.5) == 511)
        #expect(histogram.quantile(0.99) == 1000)
        let record = histogram.record
        #expect(record.log2Counts.count == Log2Histogram.bucketCount)
        #expect(record.log2Counts.reduce(0, +) == 1000)
        #expect(Log2Histogram().quantile(0.99) == 0)
    }

    @Test func `a quantile's rank is rounded up, so the 90th of three values is the third`() {
        var histogram = Log2Histogram()
        for value in [UInt64(1), 10, 100] {
            histogram.record(value)
        }
        // The values fall in the buckets topped by 1, 15 and 127 (capped at the largest value, 100).
        #expect(histogram.quantile(0.34) == 15)
        #expect(histogram.quantile(0.5) == 15)
        #expect(histogram.quantile(0.9) == 100)
        #expect(histogram.quantile(1) == 100)
        #expect(histogram.quantile(0) == 1)
    }

    @Test func `the batch takes records up to its capacity and no more`() {
        var batch = FlowBatch(capacity: 3)
        let taken = (0 ..< 4).map { _ in batch.add(.blank) }
        #expect(taken == [true, true, true, false])
        #expect(batch.filled == 3)
        batch.empty()
        #expect(batch.filled == 0)
        #expect(batch.capacity == 3)
        let again = batch.add(.blank)
        #expect(again)
        #expect(FlowBatch().capacity == 16384)
    }
}
