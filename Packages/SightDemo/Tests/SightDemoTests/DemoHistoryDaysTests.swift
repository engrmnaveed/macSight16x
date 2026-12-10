// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// What the thirty days look like over the days: a daily rhythm, quieter weekends, a battery that runs down and
/// charges each day, free space that shrinks.
struct DemoHistoryDaysTests {
    /// One quarter hour of a metric: when it falls, in UTC, and its average.
    struct Quarter {
        let hour: Int
        let weekday: Int
        /// The number of whole days since the epoch.
        let day: Int
        let average: Double

        var isWeekend: Bool {
            weekday == 1 || weekday == 7
        }
    }

    // MARK: Rhythm

    /// The quarter hours of a metric over the thirty days that have an average.
    static func thirtyDays(_ metric: MetricID) async throws -> [Quarter] {
        let history = try #require(try await Past.chartRead([metric], window: 30 * 86400, .quarterHour)[metric])
        return history.buckets.compactMap { bucket in
            guard let average = bucket.average else { return nil }
            let parts = Past.calendar.dateComponents([.hour, .weekday], from: bucket.start)
            return Quarter(
                hour: parts.hour ?? -1,
                weekday: parts.weekday ?? -1,
                day: Int(bucket.start.timeIntervalSince1970 / 86400),
                average: average
            )
        }
    }

    static func mean(_ values: [Double]) -> Double {
        values.reduce(0, +) / Double(max(values.count, 1))
    }

    /// The mean average of the quarter hours that fall in some hours of the day, on weekdays or at the weekend.
    static func mean(of quarters: [Quarter], hours: Range<Int>, weekend: Bool) -> Double {
        mean(quarters.filter { $0.isWeekend == weekend && hours.contains($0.hour) }.map(\.average))
    }

    @Test func `the processor has a daily rhythm, and quieter weekends`() async throws {
        let quarters = try await Self.thirtyDays(MetricID(CPUMetric.usage))
        let night = Self.mean(of: quarters, hours: 2 ..< 5, weekend: false)
        let busy = Self.mean(of: quarters, hours: 10 ..< 12, weekend: false)
        #expect(busy > 2.5 * night, "\(busy) by day, \(night) by night")
        let weekdays = Self.mean(of: quarters, hours: 10 ..< 17, weekend: false)
        let weekend = Self.mean(of: quarters, hours: 10 ..< 17, weekend: true)
        #expect(weekend < 0.75 * weekdays, "\(weekend) at the weekend, \(weekdays) on weekdays")
        // Each day differs: the busiest weekday is a tenth busier than the quietest.
        var days: [Int: [Double]] = [:]
        for quarter in quarters where !quarter.isWeekend {
            days[quarter.day, default: []].append(quarter.average)
        }
        let means = days.filter { $0.value.count > 90 }.values.map(Self.mean)
        #expect(means.count >= 18)
        #expect((means.max() ?? 0) > 1.1 * (means.min() ?? 1))
    }

    @Test func `memory moves with the day and the week, inside the installed memory`() async throws {
        let quarters = try await Self.thirtyDays(MetricID(MemoryMetric.used))
        let values = quarters.map(\.average)
        let installed = 24 * SampleVitals.gibibyte
        #expect((values.max() ?? 0) <= installed)
        #expect((values.min() ?? 0) > 0.4 * installed)
        #expect((values.max() ?? 0) > 1.15 * (values.min() ?? 1))
        let afternoon = Self.mean(of: quarters, hours: 14 ..< 17, weekend: false)
        let morning = Self.mean(of: quarters, hours: 4 ..< 7, weekend: false)
        #expect(afternoon > morning)
    }

    @Test func `traffic comes in bursts`() async throws {
        let quarters = try await Self.thirtyDays(MetricID(NetworkMetrics.receivedRate))
        let values = quarters.map(\.average).sorted()
        let median = values[values.count / 2]
        #expect(
            (values.last ?? 0) > 8 * median,
            "the busiest quarter hour is \((values.last ?? 0) / median) times the median"
        )
        // And the average over the days is what the counter since boot says: about 78 KB/s (41.9 GB in 6 days 4 hours).
        let average = Self.mean(values)
        #expect(average > 40000 && average < 120_000, "\(average)")
    }

    // MARK: The battery

    @Test func `the battery runs down and charges again on each of the thirty days`() async throws {
        let histories = try await Past.chartRead(
            [MetricID(BatteryMetric.charge), MetricID(BatteryMetric.state)],
            window: 30 * 86400,
            .quarterHour
        )
        let charge = try #require(histories[MetricID(BatteryMetric.charge)]).buckets
        let state = try #require(histories[MetricID(BatteryMetric.state)]).buckets
        var days: [Int: (charge: [BucketSummary], state: [BucketSummary])] = [:]
        for (charge, state) in zip(charge, state) {
            guard let charged = charge.summary, let kind = state.summary else { continue }
            let day = Int(charge.start.timeIntervalSince1970 / 86400)
            days[day, default: ([], [])].charge.append(charged)
            days[day, default: ([], [])].state.append(kind)
        }
        let whole = days.filter { $0.value.charge.count >= 90 }
        // The thirty days before the sample day, less the sample day itself and the first, part day.
        #expect(whole.count >= 28)
        let sampleDay = Int(Day.at(0, 0).timeIntervalSince1970 / 86400)
        for (day, figures) in whole where day != sampleDay {
            #expect(figures.charge.map(\.maximum).max() == 1, "full on day \(day)")
            #expect((figures.charge.map(\.minimum).min() ?? 1) < 0.8, "down on day \(day)")
            #expect(figures.state.contains { $0.maximum == 0 }, "on its battery on day \(day)")
            #expect(figures.state.contains { $0.minimum == 1 && $0.maximum == 1 }, "charging on day \(day)")
            #expect(figures.state.contains { $0.minimum == 2 && $0.maximum == 2 }, "full on its charger on day \(day)")
        }
        // A working day takes it down further than a day at the weekend.
        let lows = whole.compactMap { day, figures -> (weekend: Bool, low: Double)? in
            let weekday = Past.calendar.component(.weekday, from: Date(timeIntervalSince1970: Double(day) * 86400))
            return (weekday == 1 || weekday == 7, figures.charge.map(\.minimum).min() ?? 1)
        }
        #expect(Self.mean(lows.filter(\.weekend).map(\.low)) > Self.mean(lows.filter { !$0.weekend }.map(\.low)))
        #expect((lows.map(\.low).min() ?? 0) >= 0.2)
    }

    @Test func `the time left is given only on the battery, and the time to full only while it charges`() async throws {
        let metrics = [
            BatteryMetric.state,
            BatteryMetric.charge,
            BatteryMetric.timeToEmpty,
            BatteryMetric.timeToFull,
            PowerMetric.supply,
        ].map { MetricID($0) }
        // From Monday 10:00 to 03:00 on the sample day: 41 hours, which the minute tier keeps.
        let days = try await Past.read(metrics, from: Past.at(10, 0, daysBefore: 2), to: Past.at(3, 0), .minute)
        let states = try #require(days[metrics[0]]).buckets
        let left = try #require(days[metrics[2]]).buckets
        let full = try #require(days[metrics[3]]).buckets
        let supply = try #require(days[metrics[4]]).buckets
        var seen = Set<Double>()
        for index in states.indices {
            guard let state = states[index].summary, state.minimum == state.maximum else { continue }
            seen.insert(state.average)
            #expect((left[index].summary != nil) == (state.average == 0))
            #expect((full[index].summary != nil) == (state.average == 1))
            #expect(supply[index].summary?.average == (state.average == 0 ? 0 : 1))
        }
        #expect(seen == [0, 1, 2])
    }

    @Test func `the sample day's morning is on the charger until 08:39, and then on the battery, as the hour begins`(
    ) async throws {
        let metrics = [BatteryMetric.state, BatteryMetric.charge, BatteryMetric.timeToEmpty].map { MetricID($0) }
        let morning = try await Past.read(metrics, from: Past.at(7, 41), to: Past.at(9, 3), .minute)
        let buckets = try (0 ..< 3).map { try #require(morning[metrics[$0]]).buckets }
        for (index, start) in buckets[0].map(\.start).enumerated() {
            let onBattery = start >= Past.at(8, 39)
            #expect(buckets[0][index].summary?.average == (onBattery ? 0 : 2), "\(start)")
            #expect((buckets[2][index].summary != nil) == onBattery, "\(start)")
            if !onBattery {
                #expect(buckets[1][index].summary?.average == 1)
            }
        }
        // 94%, with a little over six hours left, where the hour's first minute has 94% and 6 h 16 min.
        let seam = try #require(buckets[1].first { $0.start == Past.at(9, 2) }?.summary)
        #expect(abs(seam.average - 0.94) < 0.0051)
        let left = try #require(buckets[2].first { $0.start == Past.at(9, 1) }?.summary).average
        #expect(abs(left - 22560) < 0.02 * 22560)
    }

    // MARK: Free space

    @Test func `free space shrinks over the weeks, falls with a large install, and recovers with a clean-up`(
    ) async throws {
        let volume = try await MetricID(DiskSpaceMetrics.free, instance: Past.startupVolume())
        let quarters = try #require(
            try await Past.chartRead([volume], window: 30 * 86400, .quarterHour)[volume]
        ).buckets.compactMap { bucket in bucket.average.map { (start: bucket.start, free: $0) } }
        // The free space the given number of days before "now".
        let daysAgo = { (days: Double) -> Double in
            let target = Day.now.addingTimeInterval(-days * 86400)
            return quarters.min { abs($0.start.timeIntervalSince(target)) < abs($1.start.timeIntervalSince(target)) }?
                .free ?? 0
        }
        // About 0.9 GB a day.
        #expect(daysAgo(30) > daysAgo(0) * 1.07)
        #expect(daysAgo(20) > daysAgo(10))
        // 21 GB less after the install 14 days ago, and 6 GB more after the clean-up 5 days ago.
        #expect(daysAgo(14.3) - daysAgo(13.9) > 15e9)
        #expect(daysAgo(4.9) - daysAgo(5.3) > 3e9)
    }
}
