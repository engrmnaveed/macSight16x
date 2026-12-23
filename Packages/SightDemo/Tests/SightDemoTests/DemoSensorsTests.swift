// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// The sample Mac's temperatures, fans and the power of its chip's parts agree with each other and with the rest of
/// the hour, as a Mac's would, and history has of them what the live app would have recorded.
struct DemoSensorsTests {
    static func values(_ name: MetricName, _ instance: MetricInstance? = nil) async throws -> [Double] {
        try await DemoVitalsFixtureTests.values(name, instance)
    }

    @Test(arguments: DemoMac.allCases)
    func `the hottest is the highest of the parts at every second, and the average is below it`(
        mac: DemoMac
    ) async throws {
        let provider = Hour.atNow(on: mac)
        var values: [MetricName: [Double]] = [:]
        for metric in await provider.metrics(of: TemperatureMetric.source) {
            values[metric.name] = try await provider.points(of: metric, since: .distantPast).map {
                try #require($0.value.knownValue)
            }
        }
        let hottest = try #require(values[TemperatureMetric.hottest])
        let sensors = try #require(values[TemperatureMetric.sensorsHottest])
        let average = try #require(values[TemperatureMetric.sensorsAverage])
        let ssd = try #require(values[TemperatureMetric.ssd])
        let battery = values[TemperatureMetric.battery]
        #expect((battery == nil) == (mac == .withoutBattery))
        #expect(hottest.count == 1800)
        for index in hottest.indices {
            let parts = [sensors[index], ssd[index]] + (battery.map { [$0[index]] } ?? [])
            #expect(hottest[index] == parts.max())
            #expect(average[index] < sensors[index])
        }
        // The install warms the Mac.
        #expect(try #require(hottest.max()) > 75)
    }

    /// The whole Mac's power is read at the same seconds. The parts leave room in it for the display and the rest.
    @Test func `the power of the parts is less than the Mac draws at every read`() async throws {
        let whole = try await Self.values(PowerMetric.draw)
        let processor = try await Self.values(ComponentPowerMetric.cpu)
        let memory = try await Self.values(ComponentPowerMetric.memory)
        let neural = try await Self.values(ComponentPowerMetric.neural)
        #expect(whole.count == processor.count && whole.count == memory.count && whole.count == neural.count)
        for index in whole.indices {
            let parts = processor[index] + memory[index] + neural[index]
            #expect(parts < whole[index] - 2, "\(parts) W of \(whole[index]) W")
        }
        #expect(Set(neural) == [0])
        #expect(try #require(processor.max()) > 14)
    }

    /// The screen shows the mean of the last six figures, which is the guide's figure as well as the last one is.
    @Test func `the mean of the last half minute reads as the figure at now`() async throws {
        for (name, words) in [(ComponentPowerMetric.cpu, "6.1 W"), (ComponentPowerMetric.memory, "1.2 W")] {
            let last = try await Self.values(name).suffix(6)
            #expect(Day.formatter.watts(last.reduce(0, +) / 6) == words)
        }
    }

    @Test func `the fans turn within their limits all hour, and faster after the install`() async throws {
        let fans = try await Hour.facts(FanFacts.self).fans
        #expect(fans.map(\.index) == [0, 1])
        for fan in fans {
            let speeds = try await Self.values(FanMetric.speed, .index(fan.index))
            let slowest = try #require(fan.minimum.knownValue)
            let fastest = try #require(fan.maximum.knownValue)
            #expect(speeds.allSatisfy { $0 >= slowest && $0 <= fastest })
            #expect(speeds.allSatisfy { $0 == $0.rounded() })
            #expect(try #require(speeds.max()) > 3400)
        }
    }

    // MARK: - History

    /// Nobody watched before the hour, and these two sources are not read then.
    @Test func `nothing of the temperatures or the parts' power was recorded before the hour`() async throws {
        let all = await Past.everyMetric()
        let metrics = await Set(all).subtracting(Past.everyMetricReadUnwatched())
        #expect(metrics.count == 5 + 3)
        let hour = Day.now.addingTimeInterval(-3600)
        let days = try await Past.read(Array(metrics), from: Past.at(0, 0, daysBefore: 1), to: Day.now, .minute)
        for (metric, history) in days {
            for bucket in history.buckets {
                if bucket.start < hour {
                    #expect(bucket.content == .unknown(.notReported), "\(metric.name.text) at \(bucket.start)")
                } else {
                    #expect(bucket.summary != nil, "\(metric.name.text) at \(bucket.start)")
                }
            }
        }
    }

    /// A fan stands still or turns at least as fast as its slowest: no minute in between.
    @Test func `the fans stand still at night and turn by day`() async throws {
        let fan = MetricID(FanMetric.speed, instance: .index(0))
        let slowest = try #require(await Hour.facts(FanFacts.self).fans.first?.minimum.knownValue)
        let day = try await Past.read([fan], from: Past.at(0, 0, daysBefore: 1), to: Past.at(0, 0), .minute)
        let minutes = try #require(day[fan]).buckets.compactMap(\.summary)
        #expect(minutes.count == 24 * 60)
        #expect(minutes.contains { $0.maximum == 0 })
        #expect(minutes.contains { $0.minimum >= slowest })
        for minute in minutes {
            #expect([minute.minimum, minute.maximum, minute.last].allSatisfy { $0 == 0 || $0 >= slowest })
        }
    }
}
