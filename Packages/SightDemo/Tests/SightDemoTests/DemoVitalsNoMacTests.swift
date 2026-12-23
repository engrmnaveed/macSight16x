// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// Demo mode reads no sensor or counter of the Mac it runs on.
///
/// The values below are written out exactly. Anything read from a Mac would change them, and continuous integration
/// runs these tests on another Mac, a virtual one, than the one they were written on. The same hour is also served
/// whatever the time zone, so nothing about where or when the app runs enters it either. `Scripts/check-imports.swift`
/// checks the other side: demo mode's code names none of the types that read the Mac.
struct DemoVitalsNoMacTests {
    /// One value of the hour, a number of seconds before "now".
    struct Pin: Sendable, CustomTestStringConvertible {
        let name: MetricName
        let instance: MetricInstance?
        let secondsBeforeNow: Int
        let value: Double

        init(_ name: MetricName, _ instance: MetricInstance? = nil, at secondsBeforeNow: Int, _ value: Double) {
            self.name = name
            self.instance = instance
            self.secondsBeforeNow = secondsBeforeNow
            self.value = value
        }

        var testDescription: String {
            "\(name.text) \(secondsBeforeNow) s before now"
        }
    }

    static let en0 = MetricInstance.named(ObservedString("en0"))
    static let disk0 = MetricInstance.named(ObservedString("disk0"))

    static let pins: [Pin] = [
        Pin(CPUMetric.usage, at: 3599, 0.15693501230274445),
        Pin(CPUMetric.usage, at: 1800, 0.19406780337423435),
        Pin(CPUMetric.usage, at: 0, 0.23),
        Pin(CPUMetric.coreUsage, .index(5), at: 2700, 0.2635030043251592),
        Pin(CPUMetric.loadFiveMinutes, at: 900, 2.0819660126054345),
        Pin(MemoryMetric.used, at: 3599, 14_167_916_544),
        Pin(MemoryMetric.used, at: 1800, 15_354_675_200),
        Pin(NetworkMetrics.receivedRate, at: 2865, 1_789_749),
        Pin(NetworkMetrics.receivedRate, at: 1, 5_195_673),
        Pin(NetworkMetrics.received, at: 3599, 41_741_633_856),
        Pin(NetworkMetrics.interfaceSentRate, en0, at: 1859, 814_278),
        Pin(DiskIOMetrics.readRate, at: 2860, 27_973_551),
        Pin(DiskIOMetrics.driveWrite, disk0, at: 3599, 2_303_565_141_817),
        Pin(BatteryMetric.charge, at: 1800, 0.86),
        Pin(BatteryMetric.timeToEmpty, at: 2865, 20640),
        Pin(BatteryMetric.voltage, at: 2865, 12.314),
        Pin(PowerMetric.draw, at: 1800, 14.402),
        Pin(GPUMetric.usage, at: 2700, 0.14),
        Pin(TemperatureMetric.hottest, at: 1800, 56.1),
        Pin(TemperatureMetric.sensorsAverage, at: 2700, 60.6),
        Pin(FanMetric.speed, .index(1), at: 1800, 2312),
        Pin(ComponentPowerMetric.cpu, at: 2700, 6.373),
        Pin(ComponentPowerMetric.memory, at: 1800, 0.985),
    ]

    /// The sum of every known value each source serves in the hour, in a fixed order.
    static let sums: [MetricSourceID: Double] = [
        "cpu": 41804.812638826785,
        "memory": 146_854_774_458_436.4,
        "network": 352_202_274_368_516,
        "disk.space": 2_736_342_005_338_112,
        "disk.io": 1.5130845085335734e16,
        "battery": 14_708_571.331999982,
        "power": 10395.053999999991,
        "gpu": 4_224_402_571_651.2563,
        // Within normal limits all hour, which is level 0.
        "thermal": 0,
        "temperature": 428_600.4000000012,
        "fans": 17_450_357,
        "component.power": 4800.6010000000015,
    ]

    @Test(arguments: pins)
    func `the hour holds the values it was written with`(pin: Pin) async throws {
        let time = Day.now.addingTimeInterval(-TimeInterval(pin.secondsBeforeNow))
        let point = try #require(await Hour.atNow.points(of: MetricID(pin.name, instance: pin.instance), since: time)
            .first)
        #expect(point.time == time)
        #expect(point.value == .known(pin.value))
    }

    @Test func `every source's hour adds up to what it was written with`() async {
        #expect(Set(Self.sums.keys) == Set(Hour.intervals.keys))
        for (source, sum) in Self.sums {
            let found = await Self.sum(of: source, on: Hour.atNow)
            #expect(found == sum, "\(source.text)")
        }
    }

    @Test func `the hour is the same in every time zone`() async throws {
        let zones = try ["America/Los_Angeles", "Asia/Kathmandu", "Pacific/Chatham"].map {
            try #require(TimeZone(identifier: $0))
        }
        for zone in zones {
            let now = DemoScenario.sampleNow(in: zone)
            let provider = DemoVitalsProvider(scenario: DemoScenario(now: now), clock: DemoClock(start: now))
            let shift = now.timeIntervalSince(Day.now)
            for source in Hour.intervals.keys {
                let metrics = await provider.metrics(of: source)
                #expect(await metrics == Hour.atNow.metrics(of: source))
                for metric in metrics {
                    let here = await provider.points(of: metric, since: .distantPast)
                    let there = await Hour.atNow.points(of: metric, since: .distantPast)
                    #expect(here.map(\.value) == there.map(\.value))
                    #expect(zip(here, there).allSatisfy { $0.time.timeIntervalSince($1.time) == shift })
                }
            }
            let boot = try #require(await provider.facts(CPUFacts.self).knownValue?.bootTime.knownValue)
            let bootHere = try #require(try await Hour.facts(CPUFacts.self).bootTime.knownValue)
            #expect(boot.timeIntervalSince(bootHere) == shift)
        }
    }

    /// The sum of every known value of a source's hour: metrics in the order of their names and instances, each one's
    /// points oldest first.
    static func sum(of source: MetricSourceID, on provider: DemoVitalsProvider) async -> Double {
        let metrics = await provider.metrics(of: source).sorted { key($0) < key($1) }
        var total = 0.0
        for metric in metrics {
            for point in await provider.points(of: metric, since: .distantPast) {
                total += point.value.knownValue ?? 0
            }
        }
        return total
    }

    static func key(_ metric: MetricID) -> String {
        switch metric.instance {
        case nil: metric.name.text
        case let .index(index): "\(metric.name.text)#\(index)"
        case let .named(name): "\(metric.name.text)@\(name.untrusted)"
        }
    }
}
