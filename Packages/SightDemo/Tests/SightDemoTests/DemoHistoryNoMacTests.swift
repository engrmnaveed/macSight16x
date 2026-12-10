// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The demo history reads nothing of the Mac it runs on, of its clock or of where it is: the same call gives the same
/// buckets on every run and every machine.
///
/// The values below are written out exactly. Anything read from a Mac would change them, and continuous integration
/// runs these tests on another Mac than the one they were written on. The history is also the same in every time
/// zone, and for the sample day on any date, since it is worked out from how long before "now" each moment is.
/// `Scripts/check-imports.swift` checks the other side: demo mode's code names none of the types that read the Mac,
/// and none of the calls that read its clock, its time zone or its locale.
struct DemoHistoryNoMacTests {
    /// One bucket of the thirty days at a quarter hour, a number of seconds from "now".
    struct Pin: Sendable, CustomTestStringConvertible {
        let name: MetricName
        let start: Date
        let summary: BucketSummary

        init(
            _ name: MetricName,
            _ start: Date,
            _ average: Double,
            _ minimum: Double,
            _ maximum: Double,
            _ last: Double,
            _ coverage: Double = 1
        ) {
            self.name = name
            self.start = start
            summary = BucketSummary(
                average: average,
                minimum: minimum,
                maximum: maximum,
                last: last,
                coverage: coverage
            )
        }

        var testDescription: String {
            "\(name.text) at \(Int(start.timeIntervalSince(Day.now))) s"
        }
    }

    static let pins: [Pin] = [
        Pin(
            CPUMetric.usage,
            Past.at(11, 0, daysBefore: 20),
            0.18517332043208917,
            0.15755155142727448,
            0.21757304310519557,
            0.20511821020271748
        ),
        Pin(
            MemoryMetric.usedShare,
            Past.at(15, 15, daysBefore: 10),
            0.5807678540547688,
            0.5791517893473307,
            0.5821088155110677,
            0.5802911122639974
        ),
        Pin(NetworkMetrics.receivedRate, Past.at(21, 0, daysBefore: 7), 80063.55, 17266, 252_554, 18310),
        Pin(DiskIOMetrics.writeRate, Past.at(14, 30, daysBefore: 3), 383_471.6, 235_736, 543_255, 401_337),
        Pin(BatteryMetric.charge, Past.at(12, 0, daysBefore: 12), 0.41316666666666674, 0.39, 0.43, 0.39),
        // A counter, a month of it, and the two sides of the boot, 6 days 4 hours before "now".
        Pin(
            NetworkMetrics.received,
            Past.at(8, 0, daysBefore: 3),
            21_469_209_165.016666,
            21_457_732_415,
            21_473_671_775,
            21_473_671_775
        ),
        Pin(
            NetworkMetrics.received,
            Past.at(5, 30, daysBefore: 6),
            210_281_532_542.55,
            210_269_170_141,
            210_294_566_849,
            210_294_566_849
        ),
        Pin(NetworkMetrics.received, Past.at(6, 30, daysBefore: 6), 15_156_526.6, 11_803_125, 18_545_010, 18_545_010),
        // The two quarter hours the absence cuts: ten minutes of the first are recorded, and four of the second.
        Pin(
            CPUMetric.usage,
            Past.at(3, 15),
            0.0818752350075361,
            0.028911777445158292,
            0.12898501531012907,
            0.06648273188697149,
            10.0 / 15
        ),
        Pin(
            CPUMetric.usage,
            Past.at(7, 30),
            0.15371182039108694,
            0.12562270886661692,
            0.17760981773776044,
            0.15651475179747742,
            4.0 / 15
        ),
    ]

    /// The sum of every known average of a metric's thirty days at a quarter hour, in time order.
    static let sums: [(MetricName, Double)] = [
        (CPUMetric.usage, 347.3915372773165),
        (MemoryMetric.usedShare, 1576.3174516684915),
        (NetworkMetrics.receivedRate, 220_944_531.20277807),
        (NetworkMetrics.sentRate, 36_748_607.71638894),
        (DiskIOMetrics.readRate, 10_687_695_375.9511),
        (DiskIOMetrics.writeRate, 14_624_741_860.69888),
        (BatteryMetric.charge, 2685.3921666666647),
        (NetworkMetrics.received, 319_531_204_024_650.8),
        (BatteryMetric.state, 4598.783333333332),
    ]

    static var thirtyDays: [MetricID] {
        Past.charted + [MetricID(NetworkMetrics.received), MetricID(BatteryMetric.state)]
    }

    @Test(arguments: pins)
    func `the history holds the values it was written with`(pin: Pin) async throws {
        let histories = try await Past.chartRead(Self.thirtyDays, window: 30 * 86400, .quarterHour)
        let history = try #require(histories[MetricID(pin.name)])
        let bucket = try #require(history.buckets.first { $0.start == pin.start })
        #expect(bucket.content == .summary(pin.summary))
    }

    @Test func `every metric's thirty days add up to what they were written with`() async throws {
        let histories = try await Past.chartRead(Self.thirtyDays, window: 30 * 86400, .quarterHour)
        #expect(Set(Self.sums.map { MetricID($0.0) }) == Set(Self.thirtyDays))
        for (name, sum) in Self.sums {
            let total = try #require(histories[MetricID(name)]).buckets.reduce(0.0) { $0 + ($1.average ?? 0) }
            #expect(total == sum, "\(name.text)")
        }
    }

    // MARK: The same everywhere

    @Test func `the same call gives the same buckets, on one provider, on two, and at once`() async throws {
        let metrics = Self.thirtyDays
        let first = try await Past.chartRead(metrics, window: 30 * 86400, .quarterHour)
        #expect(try await Past.chartRead(metrics, window: 30 * 86400, .quarterHour) == first)
        let other = DemoHistoryProvider(scenario: DemoScenario(now: Day.now), clock: DemoClock(start: Day.now))
        #expect(try await Past.chartRead(metrics, window: 30 * 86400, .quarterHour, using: other) == first)
        let day = try await Past.chartRead(Past.everyMetric(), window: 86400, .minute)
        let together = try await withThrowingTaskGroup(of: [MetricID: RecordedHistory].self) { group in
            for _ in 0 ..< 4 {
                group.addTask { try await Past.chartRead(Past.everyMetric(), window: 86400, .minute) }
            }
            return try await group.reduce(into: []) { $0.append($1) }
        }
        #expect(together.allSatisfy { $0 == day })
    }

    @Test func `the history is the same in every time zone`() async throws {
        let zones = try ["America/Los_Angeles", "Asia/Kathmandu", "Pacific/Chatham"].map {
            try #require(TimeZone(identifier: $0))
        }
        let here = try await Past.chartRead(Self.thirtyDays, window: 30 * 86400, .quarterHour)
        let minutes = try await Past.chartRead(Past.charted, window: 86400, .minute)
        for zone in zones {
            let now = DemoScenario.sampleNow(in: zone)
            let shift = now.timeIntervalSince(Day.now)
            let provider = DemoHistoryProvider(scenario: DemoScenario(now: now), clock: DemoClock(start: now))
            for (expected, resolution, window, metrics) in [
                (here, HistoryResolution.quarterHour, 30.0 * 86400, Self.thirtyDays),
                (minutes, HistoryResolution.minute, 86400.0, Past.charted),
            ] {
                let there = try await provider.history(
                    of: metrics,
                    in: DateInterval(start: now.addingTimeInterval(-window - resolution.interval), end: now),
                    resolution: resolution
                )
                for metric in metrics {
                    let one = try #require(expected[metric])
                    let two = try #require(there[metric])
                    #expect(
                        one.buckets.map(\.content) == two.buckets.map(\.content),
                        "\(metric.name.text) in \(zone.identifier)"
                    )
                    #expect(zip(one.buckets, two.buckets).allSatisfy { $1.start.timeIntervalSince($0.start) == shift })
                    #expect(zip(one.gaps, two.gaps)
                        .allSatisfy {
                            $1.from.timeIntervalSince($0.from) == shift && $1.to.timeIntervalSince($0.to) == shift
                        })
                    #expect(one.gaps.count == two.gaps.count)
                    #expect(two.recordedThrough == one.recordedThrough?.addingTimeInterval(shift))
                }
            }
        }
    }

    @Test func `the history is the same on any date the sample day is put on`() async throws {
        let shift = 100 * 86400.0
        let now = Day.now.addingTimeInterval(shift)
        let provider = DemoHistoryProvider(scenario: DemoScenario(now: now), clock: DemoClock(start: now))
        let there = try await provider.history(
            of: Self.thirtyDays,
            in: DateInterval(start: now.addingTimeInterval(-30 * 86400 - 900), end: now),
            resolution: .quarterHour
        )
        let here = try await Past.chartRead(Self.thirtyDays, window: 30 * 86400, .quarterHour)
        for metric in Self.thirtyDays {
            #expect(
                here[metric]?.buckets.map(\.content) == there[metric]?.buckets.map(\.content),
                "\(metric.name.text)"
            )
        }
    }
}
