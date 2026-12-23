// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// Measures what one read of the temperature source costs, and keeps the processor busy for a while to see that the
/// numbered sensors warm. It opens the HID event system of this Mac, which no ordinary test does, so it runs only
/// when asked for:
///
///     SIGHT_MEASURE=temperature swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter TemperatureMeasurementTests
///
/// The results are printed: costs, how many parts are covered, and by how much a temperature changed, never a
/// temperature itself. The figures in docs/engineering/vitals/temperature.md come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "temperature"))
struct TemperatureMeasurementTests {
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)

    @Test func `one read costs little`() async throws {
        let find: HIDEventSystem.Finder = { HIDEventSystem.services(matching: $0) }
        let sensors = TemperatureSensor.named(from: find)
        try #require(!sensors.isEmpty, "This Mac has no temperature sensor with a name the project knows.")

        // Two seconds apart, as the sampler reads them; on the calling thread, where the work is billed.
        var reads: [MemoryCost.Cost] = []
        for _ in 0 ..< 15 {
            try await Task.sleep(for: .seconds(2))
            reads.append(MemoryCost.time { sensors.map { $0.celsius() } }.cost)
        }
        // What a Mac whose sensors have other names pays, three times a minute.
        let lists = (0 ..< 20).map { _ in MemoryCost.time { TemperatureSensor.named(from: find) }.cost }
        // The whole source, off the pool, for the whole process.
        let source = TemperatureSource()
        _ = await source.capabilities()
        let rounds = 50
        let before = try CostRun.Usage.now()
        for _ in 0 ..< rounds {
            _ = try await source.sample(context: Self.context)
        }
        let whole = try (CostRun.Usage.now().cpuSeconds - before.cpuSeconds) / Double(rounds)

        print("Temperature source cost, \(sensors.count) sensors")
        print("| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |")
        print("|---|---|---|---|---|---|")
        print(MemoryCost.row("Every named sensor, one read every two seconds", reads))
        print(MemoryCost.row("The list of sensors and their names, in a row", lists))
        let cpu = reads.map(\.cpu).reduce(0, +) / Double(reads.count)
        print(String(format: "Source, reads in a row: %.3f ms of CPU a read, whole process", whole * 1000))
        print(String(format: "Share of one core: %.4f%% at one read every two seconds", cpu / 2 * 100))
        // A quarter of what NFR-1 allows the whole app at one-second reads.
        #expect(cpu / 2 < 0.0025)
    }

    /// Nothing macOS ships shows these temperatures, so there is nothing to compare them with. How they behave is all
    /// the evidence there is (docs/engineering/spikes/S2-sensors.md §4.6): the numbered sensors warm while the
    /// processor works.
    ///
    /// It says something only on a Mac that is otherwise quiet. On one that is busy already, the load adds nothing, the
    /// temperatures drift by a degree or so either way, and the test can fail with the source right.
    @Test func `the numbered sensors warm while this test keeps the processor busy`() async throws {
        let source = TemperatureSource()
        let capabilities = await source.capabilities()
        try #require(capabilities.isAvailable, "This Mac has no temperature sensor with a name the project knows.")
        print("Metrics covered: \(capabilities.coverage.keys.map(\.text).sorted().joined(separator: ", "))")

        let before = try await Self.figures(source)
        let load = ProcessorLoad()
        try await Task.sleep(for: .seconds(15))
        let during = try await Self.figures(source)
        load.stop()
        try await Task.sleep(for: .seconds(15))
        let after = try await Self.figures(source)

        print("| Metric | Change during the load | Change 15 s after it |")
        print("|---|---|---|")
        for (id, idle) in before.sorted(by: { $0.key.name.text < $1.key.name.text }) {
            let busy = try #require(during[id])
            let rested = try #require(after[id])
            print(String(format: "| %@ | %+.1f degrees | %+.1f degrees |", id.name.text, busy - idle, rested - idle))
        }
        let hottest = MetricID(TemperatureMetric.sensorsHottest)
        let average = MetricID(TemperatureMetric.sensorsAverage)
        #expect(try #require(during[hottest]) > #require(before[hottest]))
        #expect(try #require(during[average]) > #require(before[average]))
        for figures in [before, during, after] {
            // The hottest is never below the average, and all of them are the same sensors.
            #expect(try #require(figures[hottest]) >= #require(figures[average]))
        }
    }

    /// The median of each temperature over five reads, half a second apart.
    static func figures(_ source: TemperatureSource) async throws -> [MetricID: Double] {
        var values: [MetricID: [Double]] = [:]
        for _ in 0 ..< 5 {
            for (id, reading) in try await source.sample(context: context) {
                if case let .known(celsius) = reading {
                    values[id, default: []].append(celsius)
                }
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        return values.compactMapValues { GPUMeasurementTests.median($0) }
    }
}

/// Keeps every core busy with arithmetic from the moment it is made until it is stopped.
private final class ProcessorLoad: Sendable {
    private let isStopped = Atomic(false)

    init() {
        for _ in 0 ..< ProcessInfo.processInfo.activeProcessorCount {
            let thread = Thread { [self] in
                var value = 1.0
                while !isStopped.load(ordering: .relaxed) {
                    for _ in 0 ..< 10000 {
                        value = (value * 1.0001).truncatingRemainder(dividingBy: 1000) + 0.5
                    }
                }
                // Used, so that the arithmetic is not left out.
                precondition(value.isFinite)
            }
            thread.start()
        }
    }

    func stop() {
        isStopped.store(true, ordering: .relaxed)
    }
}
