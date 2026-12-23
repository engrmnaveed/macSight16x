// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightVitals
import Testing

/// The sample Macs differ in what the battery and power sources tell and in the battery's own temperature, and in
/// nothing else. That each one tells what the live sources would on such a Mac is `DemoVitalsCoverageTests`'s.
struct DemoMacTests {
    /// The sources a sample Mac's hardware does not change.
    static let same = Set(Hour.intervals.keys)
        .subtracting([BatteryMetric.source, PowerMetric.source, TemperatureMetric.source])

    static func session(_ mac: DemoMac) -> DemoSession {
        let session = DemoSession(scenario: Day.scenario, mac: mac)
        session.start()
        return session
    }

    @Test func `a session is on the copy guide's laptop unless told otherwise`() async {
        let session = DemoSession(scenario: Day.scenario)
        session.start()
        #expect(await session.vitals.capabilities() == Self.session(.laptop).vitals.capabilities())
        #expect(await session.vitals.facts(PowerFacts.self) == .known(PowerFacts(hasBattery: true, adapter: nil)))
    }

    /// The day, what it reports as it is played, and the per-process figures.
    @Test func `the sample day is the same without a battery`() async {
        let laptop = DemoSession(scenario: Day.scenario, mac: .laptop)
        let other = DemoSession(scenario: Day.scenario, mac: .withoutBattery)
        #expect(other.scenario == laptop.scenario)
        let streams = (laptop.connections.events(), other.connections.events())
        let processes = (laptop.processes.events(), other.processes.events())
        for session in [laptop, other] {
            session.start()
            session.clock.finish()
        }
        #expect(await collect(streams.0) == collect(streams.1))
        #expect(await collect(processes.0) == collect(processes.1))
        #expect(await other.processUsage.latest() == laptop.processUsage.latest())
    }

    @Test func `the other sources read the same without a battery, in the hour and before it`() async throws {
        let laptop = Self.session(.laptop)
        let other = Self.session(.withoutBattery)
        #expect(Self.same.count == 9)
        let from = Day.now.addingTimeInterval(-300)
        for source in Self.same {
            let metrics = await laptop.vitals.metrics(of: source)
            #expect(!metrics.isEmpty)
            #expect(await other.vitals.metrics(of: source) == metrics)
            for metric in metrics {
                #expect(await other.vitals.points(of: metric, since: from)
                    == laptop.vitals.points(of: metric, since: from))
            }
        }
        let twoDays = DateInterval(start: Day.now.addingTimeInterval(-2 * Past.day), end: Day.now)
        let charted = Past.charted.filter { $0.name != BatteryMetric.charge }
        #expect(charted.count == 6)
        #expect(try await other.history.history(of: charted, in: twoDays, resolution: .quarterHour)
            == laptop.history.history(of: charted, in: twoDays, resolution: .quarterHour))
    }

    /// The hottest is another part's than the battery's on both.
    @Test func `the temperatures are the same without a battery, but for the battery's`() async {
        let laptop = Self.session(.laptop).vitals
        let other = Self.session(.withoutBattery).vitals
        let metrics = await laptop.metrics(of: TemperatureMetric.source)
        let battery = MetricID(TemperatureMetric.battery)
        #expect(metrics.contains(battery))
        #expect(await Set(other.metrics(of: TemperatureMetric.source)) == Set(metrics).subtracting([battery]))
        for metric in metrics where metric != battery {
            #expect(await other.points(of: metric, since: .distantPast)
                == laptop.points(of: metric, since: .distantPast))
        }
    }

    /// The battery source says the hardware is not there, so nothing of it is read, reported or recorded.
    @Test func `without a battery nothing of one is read, reported or recorded`() async throws {
        let session = DemoSession(scenario: Day.scenario, mac: .withoutBattery)
        let updates = await Collector(session.vitals.updates())
        session.start()
        let battery = try #require(await session.vitals.capabilities()[BatteryMetric.source])
        #expect(battery == .unavailable(.hardwareAbsent))
        #expect(await session.vitals.latestSample(of: BatteryMetric.source) == nil)
        #expect(await session.vitals.metrics(of: BatteryMetric.source).isEmpty)
        #expect(await session.vitals.latest(of: MetricID(BatteryMetric.charge)) == nil)
        #expect(await session.vitals.points(of: MetricID(BatteryMetric.charge), since: .distantPast).isEmpty)
        #expect(try await session.history.metrics(named: BatteryMetric.charge).isEmpty)
        session.clock.finish()
        let sources = await Set(updates.finished().compactMap(\.sample?.source))
        #expect(sources == Set(Hour.intervals.keys).subtracting([BatteryMetric.source]))
    }
}
