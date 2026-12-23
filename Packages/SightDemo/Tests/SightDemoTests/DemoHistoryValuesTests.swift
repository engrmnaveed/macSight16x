// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The history's values are plausible for the Apple silicon laptop the sample data describes, and agree with each
/// other as the live metrics do: every figure inside its range, the parts adding up, a daily rhythm, a battery that
/// runs down and charges, free space that shrinks.
struct DemoHistoryValuesTests {
    static let installed = 24 * SampleVitals.gibibyte
    static let share: ClosedRange<Double> = 0 ... 1
    static let bytes: ClosedRange<Double> = 0 ... 1e18
    static let rate: ClosedRange<Double> = 0 ... 1e9

    /// The range each metric's every figure lies in. Every metric the hour serves has one, so a metric added later
    /// fails the first test below until its range is written.
    static let ranges: [MetricName: ClosedRange<Double>] = [
        CPUMetric.usage: share, CPUMetric.user: share, CPUMetric.system: share,
        CPUMetric.coreUsage: share, CPUMetric.coreUser: share, CPUMetric.coreSystem: share,
        CPUMetric.loadOneMinute: 0 ... 24, CPUMetric.loadFiveMinutes: 0 ... 24, CPUMetric.loadFifteenMinutes: 0 ... 24,
        MemoryMetric.used: 0 ... installed, MemoryMetric.usedShare: share, MemoryMetric.cached: 0 ... installed,
        MemoryMetric.app: 0 ... installed, MemoryMetric.wired: 0 ... installed,
        MemoryMetric.compressed: 0 ... installed, MemoryMetric.free: 0 ... installed,
        MemoryMetric.swapUsed: 0 ... 0, MemoryMetric.swapTotal: 0 ... 0,
        MemoryMetric.pressure: Double(MemoryPressure.normal.rawValue) ... Double(MemoryPressure.normal.rawValue),
        NetworkMetrics.received: bytes, NetworkMetrics.sent: bytes,
        NetworkMetrics.receivedRate: rate, NetworkMetrics.sentRate: rate,
        NetworkMetrics.interfaceReceived: bytes, NetworkMetrics.interfaceSent: bytes,
        NetworkMetrics.interfaceReceivedRate: rate, NetworkMetrics.interfaceSentRate: rate,
        NetworkMetrics.connectivity: Double(NetworkConnectivity.connected.rawValue)
            ... Double(NetworkConnectivity.connected.rawValue),
        NetworkMetrics.expensive: Double(NetworkPathFlag.doesNotHold.rawValue)
            ... Double(NetworkPathFlag.doesNotHold.rawValue),
        NetworkMetrics.constrained: Double(NetworkPathFlag.doesNotHold.rawValue)
            ... Double(NetworkPathFlag.doesNotHold.rawValue),
        DiskSpaceMetrics.total: 0 ... 2.1e12, DiskSpaceMetrics.free: 0 ... 2.1e12,
        DiskSpaceMetrics.available: 0 ... 2.1e12, DiskSpaceMetrics.used: 0 ... 2.1e12,
        DiskIOMetrics.readRate: rate, DiskIOMetrics.writeRate: rate,
        DiskIOMetrics.driveReadRate: rate, DiskIOMetrics.driveWriteRate: rate,
        DiskIOMetrics.driveRead: bytes, DiskIOMetrics.driveWrite: bytes,
        BatteryMetric.charge: 0.2 ... 1, BatteryMetric.state: 0 ... 3,
        BatteryMetric.timeToEmpty: 0 ... 12 * 3600, BatteryMetric.timeToFull: 0 ... 3 * 3600,
        BatteryMetric.current: -100 ... 100, BatteryMetric.voltage: 11 ... 13,
        BatteryMetric.maximumCapacity: 0.905 ... 0.915, BatteryMetric.cycles: 190 ... 212,
        PowerMetric.supply: 0 ... 2, PowerMetric.lowPowerMode: Double(LowPowerMode.disabled.rawValue)
            ... Double(LowPowerMode.disabled.rawValue),
        PowerMetric.adapterRating: 0 ... 500, PowerMetric.draw: 2 ... 60,
        GPUMetric.usage: share, GPUMetric.memoryUsed: 0 ... installed,
        ThermalMetric.level: Double(ThermalLevel.nominal.rawValue) ... Double(ThermalLevel.nominal.rawValue),
        TemperatureMetric.hottest: 40 ... 90, TemperatureMetric.sensorsHottest: 40 ... 90,
        TemperatureMetric.sensorsAverage: 35 ... 80, TemperatureMetric.ssd: 30 ... 60,
        TemperatureMetric.battery: 25 ... 40, FanMetric.speed: 0 ... SampleVitals.fanLimits.maximum,
        ComponentPowerMetric.cpu: 0 ... 30, ComponentPowerMetric.memory: 0 ... 10, ComponentPowerMetric.neural: 0 ... 0,
    ]

    @Test func `every figure of every metric is inside its range, over a week`() async throws {
        let metrics = await Past.everyMetric()
        #expect(Set(Self.ranges.keys) == Set(metrics.map(\.name)))
        let week = try await Past.chartRead(metrics, window: 7 * 86400, .quarterHour)
        var known = 0
        for (metric, history) in week {
            let range = try #require(Self.ranges[metric.name])
            for bucket in history.buckets {
                guard let summary = bucket.summary else { continue }
                known += 1
                for value in [summary.average, summary.minimum, summary.maximum, summary.last] {
                    #expect(range.contains(value), "\(metric.name.text) is \(value)")
                }
            }
        }
        #expect(known > 50000)
    }

    @Test func `the discrete metrics hold only values their type has`() async throws {
        let week = try await Past.chartRead(
            [MetricID(BatteryMetric.state), MetricID(PowerMetric.supply)],
            window: 30 * 86400,
            .quarterHour
        )
        let states = Set(BatteryState.allCases.map { Double($0.rawValue) })
        let supplies = Set(PowerSupply.allCases.map { Double($0.rawValue) })
        for bucket in try #require(week[MetricID(BatteryMetric.state)]).buckets.compactMap(\.summary) {
            #expect(states.contains(bucket.minimum) && states.contains(bucket.maximum) && states.contains(bucket.last))
        }
        for bucket in try #require(week[MetricID(PowerMetric.supply)]).buckets.compactMap(\.summary) {
            #expect(supplies.contains(bucket.minimum) && supplies.contains(bucket.maximum))
        }
    }

    // MARK: Figures that depend on each other

    @Test func `the parts add up in every minute of two days, as the live figures do`() async throws {
        let metrics = [
            CPUMetric.usage, CPUMetric.user, CPUMetric.system, MemoryMetric.used, MemoryMetric.usedShare,
            MemoryMetric.free, MemoryMetric.cached,
        ].map { MetricID($0) }
            + (0 ..< 12).map { MetricID(CPUMetric.coreUsage, instance: .index($0)) }
        let volume = try await Past.startupVolume()
        let space = [DiskSpaceMetrics.total, DiskSpaceMetrics.free, DiskSpaceMetrics.available, DiskSpaceMetrics.used]
            .map { MetricID($0, instance: volume) }
        let histories = try await Past.read(metrics + space, from: Past.at(10, 0, daysBefore: 2), to: Day.now, .minute)
        func averages(_ metric: MetricID) throws -> [Double?] {
            try #require(histories[metric]).buckets.map(\.average)
        }
        let usage = try averages(MetricID(CPUMetric.usage))
        let user = try averages(MetricID(CPUMetric.user))
        let system = try averages(MetricID(CPUMetric.system))
        let cores = try (0 ..< 12).map { try averages(MetricID(CPUMetric.coreUsage, instance: .index($0))) }
        let used = try averages(MetricID(MemoryMetric.used))
        let share = try averages(MetricID(MemoryMetric.usedShare))
        let free = try averages(MetricID(MemoryMetric.free))
        let cached = try averages(MetricID(MemoryMetric.cached))
        let total = try averages(MetricID(DiskSpaceMetrics.total, instance: volume))
        let spaceFree = try averages(MetricID(DiskSpaceMetrics.free, instance: volume))
        let available = try averages(MetricID(DiskSpaceMetrics.available, instance: volume))
        let spaceUsed = try averages(MetricID(DiskSpaceMetrics.used, instance: volume))
        var compared = 0
        for index in usage.indices {
            guard let usage = usage[index], let user = user[index], let system = system[index] else { continue }
            compared += 1
            #expect(abs(usage - (user + system)) < 1e-9)
            let coreMean = cores.compactMap { $0[index] }.reduce(0, +) / 12
            #expect(abs(coreMean - usage) < 1e-9)
            if let used = used[index], let share = share[index], let free = free[index], let cached = cached[index] {
                #expect(abs(share - used / Self.installed) < 1e-12)
                // Used, free and cached memory come to the installed memory and the purgeable pages that are counted
                // in two of them: between 0.3 and 0.6% of it (vitals/memory.md §3).
                let purgeable = (used + free + cached - Self.installed) / Self.installed
                #expect(purgeable >= 0.003 - 1e-6 && purgeable <= 0.006 + 1e-6, "\(purgeable)")
            }
            if let total = total[index], let free = spaceFree[index], let available = available[index],
               let used = spaceUsed[index]
            {
                #expect(abs(used - (total - free)) < 1)
                #expect(available >= free)
            }
        }
        // 2,880 minutes, none of them in the absence (it is 03:25 to 07:41 today, which a 48-hour read reaches).
        #expect(compared > 2800 - 256)
    }

    @Test func `the two interfaces' counters and rates add up to the totals`() async throws {
        let en0 = MetricInstance.named(ObservedString("en0"))
        let metrics = [
            MetricID(NetworkMetrics.receivedRate), MetricID(NetworkMetrics.interfaceReceivedRate, instance: en0),
            MetricID(NetworkMetrics.received), MetricID(NetworkMetrics.interfaceReceived, instance: en0),
            MetricID(DiskIOMetrics.readRate),
            MetricID(DiskIOMetrics.driveReadRate, instance: .named(ObservedString("disk0"))),
            MetricID(DiskIOMetrics.driveReadRate, instance: .named(ObservedString("disk4"))),
        ]
        let histories = try await Past.read(metrics, from: Past.at(10, 0, daysBefore: 5), to: Day.now, .quarterHour)
        let buckets = metrics.map { histories[$0]?.buckets.map(\.content) ?? [] }
        #expect(buckets[0] == buckets[1])
        #expect(buckets[2] == buckets[3])
        // The whole Mac's reads are its two drives': the external one is idle.
        #expect(buckets[4] == buckets[5])
        #expect(buckets[6].compactMap { content -> Double? in
            if case let .summary(summary) = content {
                return summary.maximum
            }
            return nil
        }.allSatisfy { $0 == 0 })
    }
}
