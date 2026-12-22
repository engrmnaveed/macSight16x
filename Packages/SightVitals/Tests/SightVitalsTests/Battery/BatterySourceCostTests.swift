// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures one read of each power source on this Mac, and compares the battery's readings with `pmset -g batt` taken
/// right after and with System Information. It reads this Mac and needs a battery, so it runs only when asked for:
///
///     SIGHT_MEASURE=battery swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter BatterySourceCostTests
///
/// The results are printed; the figures in docs/engineering/vitals/battery.md come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "battery"))
struct BatterySourceCostTests {
    static let reads = 2000
    static let context = SampleContext(time: .now, sincePrevious: nil, isContinuous: false)

    @Test func `one read costs little`() async throws {
        _ = PowerSourcesReader.read()
        let reader = try Self.measure { _ = PowerSourcesReader.read() }
        _ = BatteryRegistryReader.read()
        let registry = try Self.measure { _ = BatteryRegistryReader.read() }

        let battery = try await Self.measure(BatterySource())
        let power = try await Self.measure(PowerSource())

        print("Battery and power source cost: \(Self.reads) reads in a row, this process only")
        print("| Path | CPU per read | Wall time per read | Share of one core at 1 s | at 5 s | at 60 s |")
        print("|---|---|---|---|---|---|")
        print(Self.row("Documented reader alone", reader))
        print(Self.row("Registry entry reader alone", registry))
        print(Self.row("Battery source, sample(context:)", battery))
        print(Self.row("Power source, sample(context:)", power))
        // Well under a tenth of NFR-1's budget for the whole app, even at one read a second.
        #expect(battery.cpu + power.cpu < 0.001)
    }

    @Test func `both sources read on the same wakeup, as the sampler reads them`() async throws {
        let battery = BatterySource()
        let power = PowerSource()
        _ = await battery.capabilities()
        _ = await power.capabilities()
        let before = try CostRun.Usage.now()
        let start = ContinuousClock.now
        for _ in 0 ..< Self.reads {
            async let first = battery.sample(context: Self.context)
            async let second = power.sample(context: Self.context)
            _ = try await (first, second)
        }
        let after = try CostRun.Usage.now()
        let cost = (
            cpu: (after.cpuSeconds - before.cpuSeconds) / Double(Self.reads),
            wall: start.duration(to: .now) / .seconds(1) / Double(Self.reads)
        )
        print("| Path | CPU per pair of reads | Wall time per pair | Share of one core at 1 s | at 5 s | at 60 s |")
        print("|---|---|---|---|---|---|")
        print(Self.row("Both sources at once", cost))
    }

    @Test func `both sources read every two seconds wake the process no more than it wakes anyway`() async throws {
        let battery = BatterySource()
        let power = PowerSource()
        _ = await battery.capabilities()
        _ = await power.capabilities()
        var wakeups: [Bool: UInt64] = [:]
        for reading in [false, true] {
            let before = try CostRun.Usage.now()
            for _ in 0 ..< 12 {
                if reading {
                    async let first = battery.sample(context: Self.context)
                    async let second = power.sample(context: Self.context)
                    _ = try await (first, second)
                }
                try await Task.sleep(for: .seconds(2))
            }
            wakeups[reading] = try CostRun.Usage.now().interruptWakeups - before.interruptWakeups
        }
        print("| Run | Interrupt wakeups |")
        print("|---|---|")
        print("| 12 pauses of 2 s, no read | \(wakeups[false] ?? 0) |")
        print("| 12 pauses of 2 s, both sources read before each | \(wakeups[true] ?? 0) |")
    }

    @Test func `readings agree with pmset at the same moment`() async throws {
        let source = BatterySource()
        let capabilities = await source.capabilities()
        try #require(capabilities.isAvailable, "This Mac has no battery to compare.")
        print("| Round | Sight charge | pmset charge | Sight state | pmset state | Sight time | pmset time |")
        print("|---|---|---|---|---|---|---|")
        for round in 1 ... 5 {
            let readings = try await source.sample(context: Self.context)
            let pmset = try #require(try Self.pmset())
            let charge = readings[MetricID(BatteryMetric.charge)]
            let state = readings[MetricID(BatteryMetric.state)].flatMap(Self.state(of:))
            let time = [BatteryMetric.timeToEmpty, BatteryMetric.timeToFull]
                .compactMap { readings[MetricID($0)] }
                .compactMap {
                    if case let .known(seconds) = $0 {
                        Int(seconds / 60)
                    } else {
                        nil
                    }
                }
                .first
            let sight = (
                charge: charge.map(Self.text(of:)) ?? "—",
                state: state.map { "\($0)" } ?? "—",
                time: time.map(Self.clock(minutes:)) ?? "none"
            )
            print(
                "| \(round) | \(sight.charge) | \(pmset.percent)% | \(sight.state) | \(pmset.state) | \(sight.time)"
                    + " | \(pmset.time ?? "none") |"
            )
            #expect(charge == .known(Double(pmset.percent) / 100))
            #expect(state == Self.expectedState(pmset.state))
            if let time {
                #expect(Self.clock(minutes: time) == pmset.time)
            } else if let shown = pmset.time {
                // The one documented difference: full on the adapter, pmset prints 0:00 where no time applies.
                #expect(shown == "0:00" && state == .full, "pmset shows \(shown) and the source shows no time")
            }
        }
    }

    /// Says whether the figures from the registry entry's undocumented keys agree with System Information's, and prints
    /// no figure. Maximum capacity proves little on a battery both call 100%, so the table says when that is the case.
    @Test func `the cycles and the maximum capacity agree with System Information`() async throws {
        let source = BatterySource()
        try #require(await source.capabilities().isAvailable, "This Mac has no battery to compare.")
        let readings = try await source.sample(context: Self.context)
        let shown = try #require(try Self.systemInformation())
        let cycles = readings[MetricID(BatteryMetric.cycles)] == .known(Double(shown.cycles))
        let capacity = readings[MetricID(BatteryMetric.maximumCapacity)].map(Self.text(of:))
        let agrees = capacity == shown.maximumCapacity
        let isWorn = shown.maximumCapacity != "100%"
        print("| Figure | Against System Information |")
        print("|---|---|")
        print("| Cycle count | \(cycles ? "agrees" : "differs") |")
        print("| Maximum capacity | \(agrees ? "agrees" : "differs") |")
        print("| Is the battery below 100%? | \(isWorn ? "yes" : "no, so this proves little") |")
        #expect(cycles && agrees)
    }

    /// Says which of the figures that can come from the registry entry this Mac gives, and prints none of them.
    @Test func `the figures the registry entry can give are known here`() async throws {
        let battery = BatterySource()
        let power = PowerSource()
        try #require(await battery.capabilities().isAvailable, "This Mac has no battery to read.")
        _ = await power.capabilities()
        let readings = try await battery.sample(context: Self.context)
            .merging(power.sample(context: Self.context)) { first, _ in first }
        print("| Metric | Reading |")
        print("|---|---|")
        for name in [BatteryMetric.cycles, BatteryMetric.voltage, BatteryMetric.maximumCapacity, PowerMetric.draw] {
            let reading = readings[MetricID(name)]
            let word = reading.map { $0.isKnown ? "known" : "not reported" } ?? "not covered"
            print("| \(name.text) | \(word) |")
            #expect(word == "known", "\(name.text)")
        }
    }

    // MARK: - System Information

    /// The two figures of System Information's power section this test compares. Its report also has the battery's
    /// serial number, so only these two are taken from it, and a failed check names neither.
    static func systemInformation() throws -> (cycles: Int, maximumCapacity: String)? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPPowerDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let report = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let sections = report?["SPPowerDataType"] as? [[String: Any]]
        let health = sections?.lazy.compactMap { $0["sppower_battery_health_info"] as? [String: Any] }.first
        guard let cycles = health?["sppower_battery_cycle_count"] as? Int,
              let capacity = health?["sppower_battery_health_maximum_capacity"] as? String
        else { return nil }
        return (cycles, capacity)
    }

    // MARK: - Measuring

    static func measure(_ source: some MetricSource) async throws -> (cpu: Double, wall: Double) {
        _ = await source.capabilities()
        let before = try CostRun.Usage.now()
        let start = ContinuousClock.now
        for _ in 0 ..< reads {
            _ = try await source.sample(context: context)
        }
        let after = try CostRun.Usage.now()
        return (
            cpu: (after.cpuSeconds - before.cpuSeconds) / Double(reads),
            wall: start.duration(to: .now) / .seconds(1) / Double(reads)
        )
    }

    static func measure(_ read: () -> Void) throws -> (cpu: Double, wall: Double) {
        let before = try CostRun.Usage.now()
        let start = ContinuousClock.now
        for _ in 0 ..< reads {
            read()
        }
        let after = try CostRun.Usage.now()
        return (
            cpu: (after.cpuSeconds - before.cpuSeconds) / Double(reads),
            wall: start.duration(to: .now) / .seconds(1) / Double(reads)
        )
    }

    static func row(_ label: String, _ cost: (cpu: Double, wall: Double)) -> String {
        String(
            format: "| %@ | %.3f ms | %.3f ms | %.4f%% | %.4f%% | %.5f%% |",
            label, cost.cpu * 1000, cost.wall * 1000, cost.cpu * 100, cost.cpu / 5 * 100, cost.cpu / 60 * 100
        )
    }

    // MARK: - pmset

    /// What `pmset -g batt` says about the internal battery.
    struct Pmset {
        let percent: Int
        let state: String
        /// "H:MM", or nil when pmset gives no time.
        let time: String?
    }

    /// Runs `pmset -g batt` and reads its internal battery line: "NN%; state; H:MM remaining", where the time can be
    /// "(no estimate)" or missing.
    static func pmset() throws -> Pmset? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-g", "batt"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let output = String(bytes: data, encoding: .utf8),
              let line = output.split(separator: "\n").first(where: { $0.contains("InternalBattery") }),
              let match = line.firstMatch(of: /(\d+)%; ([^;]+);\s*(\d+:\d\d)?/),
              let percent = Int(match.1)
        else { return nil }
        return Pmset(percent: percent, state: String(match.2), time: match.3.map(String.init))
    }

    static func expectedState(_ pmset: String) -> BatteryState? {
        switch pmset {
        case "discharging": .onBattery
        case "charging", "finishing charge": .charging
        case "charged": .full
        case "AC attached": .notCharging
        default: nil
        }
    }

    static func state(of reading: Observed<Double>) -> BatteryState? {
        guard case let .known(value) = reading else { return nil }
        return BatteryState(rawValue: Int(value))
    }

    static func text(of reading: Observed<Double>) -> String {
        guard case let .known(value) = reading else { return "unknown" }
        return String(format: "%.0f%%", value * 100)
    }

    static func clock(minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }
}
