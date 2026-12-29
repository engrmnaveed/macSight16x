// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures what one read of the component power source costs, how evenly its figures come, and whether subscribing
/// and reading leave memory behind. It subscribes to this Mac's energy counters, which no ordinary test does, so it
/// runs only when asked for:
///
///     SIGHT_MEASURE=power swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter ComponentPowerMeasurementTests
///
/// The one that measures memory is run with `env -u MallocNanoZone` too, since that changes what is given back to the
/// system. The results are printed: costs, when the counters move, and how far the figures lie apart, never a figure
/// in watts. What docs/engineering/vitals/component-power.md says was measured comes from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "power"))
struct ComponentPowerMeasurementTests {
    static let subscribe: ReportLibrary.Opener = { group, isWanted throws(ReportFailure) in
        try ReportLibrary.subscribe(to: group, where: isWanted)
    }

    @Test func `one read costs little`() async throws {
        let subscription = try EnergySubscription(from: Self.subscribe)

        // Five seconds apart, as the sampler reads them; on the calling thread, where the work is billed.
        var reads: [MemoryCost.Cost] = []
        for _ in 0 ..< 12 {
            try await Task.sleep(for: .seconds(5))
            reads.append(MemoryCost.time { subscription.report() }.cost)
        }
        let row = (0 ..< 50).map { _ in MemoryCost.time { subscription.report() }.cost }
        // One channel in place of all, to see whether the cost is a channel's or a report's.
        let one = try ReportLibrary.subscribe(to: PowerComponent.group) { $0 == "CPU Energy" }
        let ofOne = (0 ..< 50).map { _ in MemoryCost.time { one() }.cost }
        // What the first look pays: the list of the group, the subscription and a first report.
        let looks = try (0 ..< 20).map { _ in
            try MemoryCost.time { try EnergySubscription(from: Self.subscribe) }.cost
        }
        // The whole source, off the pool, for the whole process.
        let source = ComponentPowerSource()
        _ = await source.capabilities()
        let rounds = 50
        let before = try CostRun.Usage.now()
        for _ in 0 ..< rounds {
            _ = try await source.sample(context: ComponentPowerSourceTests.first)
        }
        let whole = try (CostRun.Usage.now().cpuSeconds - before.cpuSeconds) / Double(rounds)

        print("Component power source cost, \(subscription.channels.count) components")
        print("| Call | Calls | Mean wall time | Median | 99th percentile | Mean CPU time |")
        print("|---|---|---|---|---|---|")
        print(MemoryCost.row("A report, one read every five seconds", reads))
        print(MemoryCost.row("A report, in a row", row))
        print(MemoryCost.row("A report on the processor's channel alone, in a row", ofOne))
        print(MemoryCost.row("The list, a subscription and a first report, in a row", looks))
        let cpu = reads.map(\.cpu).reduce(0, +) / Double(reads.count)
        print(String(format: "Source, reads in a row: %.3f ms of CPU a read, whole process", whole * 1000))
        print(String(format: "Share of one core: %.4f%% at one read every five seconds", cpu / 5 * 100))
        // Half of what NFR-1 allows the whole app at one-second reads.
        #expect(cpu / 5 < 0.005)
    }

    /// The first look of a run waits for the counters to move, and on a Mac whose counters stand still it takes all the
    /// time it may.
    @Test func `the first look of a run takes as long as the counters do to move`() async {
        let clock = ContinuousClock()
        for round in 1 ... 5 {
            let source = ComponentPowerSource()
            var looks: [String] = []
            for _ in 0 ..< 2 {
                let start = clock.now
                let parts = await source.capabilities().coverage.count
                looks.append(String(format: "%.2f s, %d parts", start.duration(to: clock.now) / .seconds(1), parts))
                await source.letGo()
            }
            print("Round \(round): the first look \(looks[0]); the next \(looks[1])")
        }
    }

    /// When the counters move decides how even a figure over five seconds can be.
    @Test func `the counters go up and never down, a step at a time`() async throws {
        let read = try ReportLibrary.subscribe(to: PowerComponent.group) { PowerComponent(channelNamed: $0) != nil }
        let clock = ContinuousClock()
        let start = clock.now
        var last: [String: Int64] = [:]
        var steps: [String: [Double]] = [:]
        while start.duration(to: clock.now) < .seconds(40) {
            for channel in try #require(read()) {
                let change = channel.value - (last[channel.name] ?? channel.value)
                #expect(change >= 0)
                last[channel.name] = channel.value
                steps[channel.name, default: []] += change > 0 ? [start.duration(to: clock.now) / .seconds(1)] : []
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        for (name, times) in steps.sorted(by: { $0.key < $1.key }) {
            let between = zip(times.dropFirst(), times).map { $0 - $1 }
            print(String(
                format: "%@: %d steps in 40 s; %.1f to %.1f s apart, median %.1f s", name, times.count,
                between.min() ?? 0, between.max() ?? 0, GPUMeasurementTests.median(between) ?? 0
            ))
        }
    }

    /// Nothing macOS ships shows these figures without an administrator's rights, so there is nothing here to compare
    /// them with. That each one is known, and within its range by far, is what can be checked.
    @Test func `read every five seconds, every figure is known`() async throws {
        let source = ComponentPowerSource()
        try #require(await source.capabilities().isAvailable, "No counter has a name the project knows.")
        _ = try await source.sample(context: ComponentPowerSourceTests.first)
        let clock = ContinuousClock()
        var previous = clock.now
        var figures: [MetricID: [Double]] = [:]
        for _ in 0 ..< 24 {
            try await Task.sleep(for: .seconds(5))
            let now = clock.now
            let elapsed = previous.duration(to: now)
            previous = now
            let readings = try await source.sample(
                context: SampleContext(time: .now, sincePrevious: elapsed, isContinuous: true)
            )
            for (metric, reading) in readings {
                guard case let .known(watts) = reading else {
                    Issue.record("\(metric.name.text) is unknown.")
                    continue
                }
                figures[metric, default: []].append(watts)
            }
        }
        for component in PowerComponent.allCases {
            guard let watts = figures[MetricID(component.metric)], let median = GPUMeasurementTests.median(watts),
                  let least = watts.min(), let most = watts.max()
            else { continue }
            print(String(
                format: "%@: %d figures, the lowest %.2f and the highest %.2f of the median; the highest is %.0f%% of "
                    + "what is believed", component.metric.text, watts.count, median > 0 ? least / median : 1,
                median > 0 ? most / median : 1, most / component.most * 100
            ))
        }
    }

    /// The library's objects are made in C and handed over with a promise about who releases them, worked out by
    /// calling it. If it were wrong one way, memory would grow with every read or every look.
    @Test func `reads and looks leave no memory behind`() async throws {
        let source = ComponentPowerSource()
        func grown(by rounds: Int, _ body: () async throws -> Void) async throws -> Double {
            let before = try OffPoolReaderCostTests.footprint()
            for _ in 0 ..< rounds {
                try await body()
            }
            return try Double(Int64(OffPoolReaderCostTests.footprint()) - Int64(before)) / 1000
        }
        let read = { _ = try await source.sample(context: ComponentPowerSourceTests.first) }
        let look = {
            await source.letGo()
            _ = await source.capabilities()
        }
        // The first ones fill the caches of the frameworks.
        _ = try await grown(by: 20, look)
        _ = try await grown(by: 200, read)
        for round in 1 ... 3 {
            let reads = try await grown(by: 1000, read)
            let looks = try await grown(by: 100, look)
            print(String(format: "Round %d: 1,000 reads grew by %.0f KB, 100 looks by %.0f KB", round, reads, looks))
        }
    }

    /// A subscription is a connection to a part of the system. Dropped, it has to be closed too, which memory does not
    /// show.
    @Test func `a subscription that is dropped leaves no port open`() async throws {
        let source = ComponentPowerSource()
        func look(_ times: Int) async {
            for _ in 0 ..< times {
                await source.letGo()
                _ = await source.capabilities()
            }
        }
        await look(5)
        let before = try Self.ports()
        await look(50)
        let after = try Self.ports()
        print("Ports of this process: \(before) before 50 more looks, \(after) after them")
        // Other parts of the process open and close a few.
        #expect(after < before + 25)
    }

    /// How many Mach port names this process holds.
    static func ports() throws -> Int {
        var names: mach_port_name_array_t?
        var types: mach_port_type_array_t?
        var nameCount: mach_msg_type_number_t = 0
        var typeCount: mach_msg_type_number_t = 0
        guard mach_port_names(mach_task_self_, &names, &nameCount, &types, &typeCount) == KERN_SUCCESS else {
            throw CostRun.Failure.usageUnreadable
        }
        let size = vm_size_t(MemoryLayout<UInt32>.size)
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: names)), vm_size_t(nameCount) * size)
        vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: types)), vm_size_t(typeCount) * size)
        return Int(nameCount)
    }
}
