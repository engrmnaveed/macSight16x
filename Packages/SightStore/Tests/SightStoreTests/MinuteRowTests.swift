// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightStore
import SightVitals
import Testing

struct MinuteRowTests {
    static func point(_ value: Observed<Double>) -> MetricPoint {
        MetricPoint(time: StoreFixture.midnight, value: value)
    }

    @Test func `a minute keeps the mean, lowest, highest and last known reading and counts the unknown`() {
        let row = MinuteRow(start: 60, points: [
            Self.point(.known(3)), Self.point(.unknown(.notReported)), Self.point(.known(1)),
            Self.point(.known(5)), Self.point(.unknown(.notCovered)),
        ])
        #expect(row == MinuteRow(start: 60, mean: 3, lowest: 1, highest: 5, latest: 5, readings: 3, unknown: 2))
        #expect(row.content(overlapsGap: false) == .summary(BucketSummary(
            average: 3, minimum: 1, maximum: 5, last: 5, coverage: 0.6
        )))
    }

    @Test func `a minute of unknown readings is unknown, and a value that is not a finite number counts as unknown`() {
        let row = MinuteRow(start: 0, points: [
            Self.point(.unknown(.notReported)), Self.point(.known(.nan)), Self.point(.known(.infinity)),
        ])
        #expect(row == MinuteRow(start: 0, mean: nil, lowest: nil, highest: nil, latest: nil, readings: 0, unknown: 3))
        #expect(row.content(overlapsGap: false) == .unknown(.notReported))
    }

    @Test func `a quiet minute is no read due unless a gap overlaps it`() {
        #expect(MinuteRow.quiet(at: 0).content(overlapsGap: false) == .noReadDue)
        #expect(MinuteRow.quiet(at: 0).content(overlapsGap: true) == .unknown(.notReported))
    }

    @Test func `coarse buckets take the mean of the minutes' means and the last of the latest known minute`() {
        let minutes = [
            MinuteRow(start: 0, mean: 10, lowest: 5, highest: 20, latest: 12, readings: 60, unknown: 0),
            MinuteRow(start: 60, mean: 30, lowest: 30, highest: 30, latest: 30, readings: 1, unknown: 0),
            MinuteRow(start: 120, mean: nil, lowest: nil, highest: nil, latest: nil, readings: 0, unknown: 4),
            .quiet(at: 180),
            MinuteRow(start: 900, mean: 7, lowest: 7, highest: 7, latest: 7, readings: 1, unknown: 0),
        ]
        let quarters = CoarseRow.combine(minutes.reversed(), every: 900)
        #expect(quarters == [
            CoarseRow(
                start: 0,
                mean: 20,
                lowest: 5,
                highest: 30,
                latest: 30,
                minutes: 2,
                unknownMinutes: 1,
                quietMinutes: 1
            ),
            CoarseRow(
                start: 900,
                mean: 7,
                lowest: 7,
                highest: 7,
                latest: 7,
                minutes: 1,
                unknownMinutes: 0,
                quietMinutes: 0
            ),
        ])
        #expect(quarters[0].content(bucketMinutes: 15) == .summary(BucketSummary(
            average: 20, minimum: 5, maximum: 30, last: 30, coverage: 2.0 / 14
        )))
    }

    @Test func `a coarse bucket whose every minute was quiet is itself quiet, and never divides by zero`() {
        let quiet = (0 ..< 15).map { MinuteRow.quiet(at: Int64($0) * 60) }
        let bucket = CoarseRow.combine(quiet, every: 900)
        #expect(bucket.map { $0.content(bucketMinutes: 15) } == [.noReadDue])
        let partly = CoarseRow.combine(Array(quiet.prefix(10)), every: 900)
        #expect(partly.map { $0.content(bucketMinutes: 15) } == [.unknown(.notReported)])
        let oddCount = CoarseRow(
            start: 0, mean: 1, lowest: 1, highest: 1, latest: 1, minutes: 3, unknownMinutes: 0, quietMinutes: 15
        )
        #expect(oddCount.content(bucketMinutes: 15).isSummary(coverage: 1))
    }

    @Test(arguments: [(Int64(-1), Int64(60), Int64(-1)), (-60, 60, -1), (59, 60, 0), (0, 900, 0)])
    func `division rounds toward negative infinity`(value: Int64, divisor: Int64, expected: Int64) {
        #expect(floorDivide(value, divisor) == expected)
    }
}

extension HistoryBucket.Content {
    func isSummary(coverage: Double) -> Bool {
        if case let .summary(summary) = self {
            return summary.coverage == coverage
        }
        return false
    }
}
