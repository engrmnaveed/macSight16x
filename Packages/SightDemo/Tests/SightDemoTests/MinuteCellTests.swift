// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// A minute and the buckets made of minutes hold what the store's tables hold (docs/engineering/store.md §3 to §5):
/// the same arithmetic, in the same order, and the same words for a minute in which nothing was known or no read was
/// due.
struct MinuteCellTests {
    static func tally(_ readings: [Observed<Double>]) -> MinuteCell {
        var tally = MinuteCell.Tally()
        for reading in readings {
            tally.add(reading)
        }
        return tally.cell
    }

    static func cell(mean: Double, lowest: Double, highest: Double, latest: Double) -> MinuteCell {
        MinuteCell(readings: 4, unknown: 0, mean: mean, lowest: lowest, highest: highest, latest: latest)
    }

    @Test func `a minute is the mean, lowest, highest and last of what was known, and the share that was`() {
        let cell = Self.tally([.known(4), .unknown(.notReported), .known(2), .known(9), .known(5)])
        #expect(cell == MinuteCell(readings: 4, unknown: 1, mean: 5, lowest: 2, highest: 9, latest: 5))
        #expect(MinuteCell.content(of: cell) == .summary(BucketSummary(
            average: 5,
            minimum: 2,
            maximum: 9,
            last: 5,
            coverage: 0.8
        )))
    }

    @Test func `a value that is not a finite number counts as unknown`() {
        let cell = Self.tally([.known(.nan), .known(.infinity), .known(-.infinity), .known(3)])
        #expect(cell.readings == 1 && cell.unknown == 3)
        #expect(cell.mean == 3 && cell.lowest == 3 && cell.highest == 3 && cell.latest == 3)
    }

    @Test func `a minute with nothing known is unknown, one with no read due is quiet, one not recorded is unknown`() {
        #expect(MinuteCell
            .content(of: Self.tally([.unknown(.notReported), .unknown(.notCovered)])) == .unknown(.notReported))
        #expect(MinuteCell.content(of: Self.tally([])) == .noReadDue)
        #expect(Self.tally([]).isQuiet)
        #expect(MinuteCell.content(of: nil) == .unknown(.notReported))
    }

    @Test func `a bucket is the mean of its minutes, with their lowest and highest and the last of the latest`() {
        let minutes: [MinuteCell?] = [
            Self.cell(mean: 2, lowest: 1, highest: 3, latest: 2.5),
            nil,
            Self.cell(mean: 6, lowest: 4, highest: 9, latest: 7),
            Self.tally([.unknown(.notReported)]),
            Self.cell(mean: 10, lowest: 8, highest: 12, latest: 11),
        ]
        // Three minutes with a reading, in five: the one not recorded and the one read to nothing do not count.
        #expect(MinuteCell.content(combining: minutes, bucketMinutes: 5) == .summary(BucketSummary(
            average: 6,
            minimum: 1,
            maximum: 12,
            last: 11,
            coverage: 3.0 / 5
        )))
    }

    @Test func `quiet minutes are left out of what a bucket is judged by, and a bucket of them is quiet`() {
        let quiet = Self.tally([])
        let known = Self.cell(mean: 3, lowest: 2, highest: 4, latest: 3)
        // One known minute and fourteen in which no read was due: all of the bucket that was due.
        let some = MinuteCell.content(combining: [known] + Array(repeating: quiet, count: 14), bucketMinutes: 15)
        #expect(some == .summary(BucketSummary(average: 3, minimum: 2, maximum: 4, last: 3, coverage: 1)))
        #expect(MinuteCell.content(combining: Array(repeating: quiet, count: 15), bucketMinutes: 15) == .noReadDue)
        // Some quiet and some not recorded is not quiet: it is unknown.
        #expect(MinuteCell.content(combining: [quiet, nil, nil], bucketMinutes: 3) == .unknown(.notReported))
        #expect(MinuteCell.content(combining: [], bucketMinutes: 15) == .unknown(.notReported))
    }

    // MARK: A source that is read less often than every minute

    /// A source of one constant metric, read as slowly as asked, whether or not someone looks.
    static func slow(every seconds: Int) -> DemoHistoryProvider {
        let source = DemoSourceVitals(
            id: "cpu",
            capabilities: SourceCapabilities(
                coverage: [CPUMetric.usage: .exact],
                rule: SamplingRule(whileWatched: .seconds(seconds), otherwise: .seconds(seconds))
            ),
            facts: nil,
            series: [DemoSeries(CPUMetric.usage) { _ in 0.5 }]
        )
        return DemoHistoryProvider(
            vitals: DemoVitals(sources: [source], now: Day.now),
            clock: DemoClock(start: Day.now)
        )
    }

    @Test func `a source read every two minutes has a quiet minute between its reads, in the hour and before it`(
    ) async throws {
        let metric = MetricID(CPUMetric.usage)
        let provider = Self.slow(every: 120)
        // The first is in the hour, which is read on its own grid, the second before it, where a read is due in every
        // other minute.
        for start in [Past.at(9, 30), Past.at(8, 0)] {
            let end = start.addingTimeInterval(20 * 60)
            let minutes = try #require(try await Past
                .read([metric], from: start, to: end, .minute, using: provider)[metric])
            #expect(minutes.buckets.count == 20)
            let kinds = minutes.buckets.map { bucket -> String in
                switch bucket.content {
                case .summary: "read"
                case .noReadDue: "quiet"
                case .unknown: "unknown"
                }
            }
            #expect(kinds.filter { $0 == "read" }.count == 10, "\(kinds)")
            #expect(kinds.filter { $0 == "quiet" }.count == 10, "\(kinds)")
            #expect(zip(kinds, kinds.dropFirst()).allSatisfy { $0 != $1 }, "\(kinds)")
            // A quarter hour of them is judged by the minutes in which a read was due: all of them were read.
            let quarters = try #require(try await Past.read(
                [metric],
                from: start,
                to: end,
                .quarterHour,
                using: provider
            )[metric])
            #expect(quarters.buckets.compactMap(\.summary).allSatisfy { $0.coverage == 1 && $0.average == 0.5 })
        }
    }

    @Test func `a source read every half hour leaves whole quarter hours in which no read was due`() async throws {
        let metric = MetricID(CPUMetric.usage)
        let provider = Self.slow(every: 1800)
        let quarters = try #require(
            try await Past
                .read([metric], from: Past.at(7, 45), to: Past.at(9, 0), .quarterHour, using: provider)[metric]
        )
        #expect(quarters.buckets.count == 5)
        // The grid is whole half hours of UTC time, so the reads are in the quarter hours that start on the hour and
        // the half hour, and the others are quiet from end to end.
        for bucket in quarters.buckets {
            if Past.calendar.component(.minute, from: bucket.start) % 30 == 0 {
                #expect(bucket.summary?.coverage == 1 && bucket.summary?.average == 0.5, "\(bucket.start)")
            } else {
                #expect(bucket.content == .noReadDue, "\(bucket.start)")
            }
        }
    }
}
