// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// The meter over the copy guide's sample hour, read from the demo provider's own points at 10:02.
///
/// The points become a view's metrics here in the plainest way: each point as it is, every source available, read
/// every second. The app's own mapping, with capabilities and each source's interval, is built with the status item
/// and Glance.
@Suite(.hangCeiling)
struct MeterDemoHourTests {
    static let now = DemoScenario.sampleNow(in: .gmt)

    /// A provider whose clock stands at 10:02.
    static let provider = DemoVitalsProvider(scenario: DemoScenario(now: now), clock: DemoClock(start: now))

    /// A metric's points since a time, as a view's series read every second.
    static func series(_ name: MetricName, since start: Date) async -> VitalSeries {
        let points = await provider.points(of: MetricID(name), since: start)
        return VitalSeries(readInterval: 1, points: points.map { VitalPoint(time: $0.time, reading: $0.value) })
    }

    static func metric(_ name: MetricName, _ unit: VitalUnit) async -> VitalMetric {
        await VitalMetric(
            unit: unit,
            availability: .available,
            series: series(name, since: now.addingTimeInterval(-60))
        )
    }

    /// Pressure as a reading of `MemoryMetric.pressure`; the sample hour is at normal throughout.
    static func pressure() async throws -> MemoryPressureState {
        let point = try #require(await provider.latest(of: MetricID(MemoryMetric.pressure)))
        guard case let .known(value) = point.value, MemoryPressure(rawValue: Int(value)) == .normal else {
            Issue.record("The sample hour's pressure is not normal at 10:02")
            return .notReadYet
        }
        return .normal
    }

    @Test func `at 10:02 the sample hour lights one, two, four and no cells`() async throws {
        let hourAgo = Self.now.addingTimeInterval(-3600)
        var quantizer = MeterQuantizer()
        await quantizer.recordNetworkHour(
            received: Self.series(NetworkMetrics.receivedRate, since: hourAgo),
            sent: Self.series(NetworkMetrics.sentRate, since: hourAgo),
            now: Self.now
        )
        let readings = try await MeterReadings(
            now: Self.now,
            cpu: Self.metric(CPUMetric.usage, .fraction),
            memory: Self.metric(MemoryMetric.usedShare, .fraction),
            memoryPressure: Self.pressure(),
            received: Self.metric(NetworkMetrics.receivedRate, .bytesPerSecond),
            sent: Self.metric(NetworkMetrics.sentRate, .bytesPerSecond)
        )
        // 23% CPU and 61% memory at normal pressure. Network: 4.2 MB/s received and 310 KB/s sent is 4.51 MB/s,
        // against the hour's peak of about 5.5 MB/s a minute before: 4 · ln 4510 ÷ ln 5518 is 3.9, so four cells.
        // A5 draws two; views.md §6.3 lists the difference for design.
        #expect(quantizer.picture(for: readings) == MeterPicture(cpu: 1, memory: 2, network: 4, agents: 0))
    }
}
