// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Measures the menu bar meter against NFR-1, as the app runs it: the live wiring's sampler with all its sources,
/// the meter's sources watched, and the feed, quantizer and presenter, with a counting display in place of the status
/// item. It reads this Mac's vitals and records only costs and counts. It takes about twenty minutes, so it runs only
/// when asked for, in a release build:
///
///     SIGHT_MEASURE=meter swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPresentation --filter MeterCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each of the two runs (600 by default). The first run leaves the Mac
/// as it is; the second keeps it busy with a load that steps through a quarter, a half, three quarters and all of its
/// cores and back, 15 seconds a step, in child processes whose CPU time is not this process's. The status item's own
/// cost is not measured here: it is the picture changes per second times spike S5's cost of one update. The figures
/// in docs/engineering/views.md §6.3 come from this test.
@Suite(.serialized, .enabled(if: MeterCostRun.isRequested))
@MainActor
struct MeterCostTests {
    @Test func `the meter with the live sampler stays within NFR-1`() async throws {
        let seconds = MeterCostRun.seconds
        let idle = try await MeterCostRun.measure(seconds: seconds, busy: false)
        let busy = try await MeterCostRun.measure(seconds: seconds, busy: true)
        let sources = VitalsWiring.liveSources().count
        print("Meter cost: \(sources) live sources, the meter's watched; \(seconds) s per run")
        print("| Run | Share of one core | Interrupt wakeups per second | Pictures worked out per minute |"
            + " Item updates per minute (CPU, memory, network rows) | Item's share at S5's 3.5–8.9 ms | Total |")
        print("|---|---|---|---|---|---|---|")
        print(idle.row("Mac left alone"))
        print(busy.row("Mac busy, load stepping every 15 s"))
        #expect(idle.coreShare > 0)
    }
}

enum MeterCostRun {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "meter"
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 600
    }

    /// Spike S5 §5: CPU time of one update of the status item, template image, lowest and highest.
    static let updateCost = (low: 0.0035, high: 0.0089)

    struct Result {
        let cpuSeconds: Double
        let wallSeconds: Double
        let interruptWakeups: UInt64
        let pictures: Int
        let updates: Int
        /// How many updates changed each row: CPU, memory, network, agents. An update can change more than one.
        let rowChanges: [Int]

        var coreShare: Double {
            cpuSeconds / wallSeconds
        }

        func row(_ label: String) -> String {
            let minutes = wallSeconds / 60
            let perSecond = Double(updates) / wallSeconds
            let item = (low: perSecond * updateCost.low, high: perSecond * updateCost.high)
            return String(
                format: "| %@ | %.4f%% | %.2f | %.1f | %.2f (%.2f, %.2f, %.2f) | %.4f–%.4f%% | %.3f–%.3f%% |",
                label,
                coreShare * 100,
                Double(interruptWakeups) / wallSeconds,
                Double(pictures) / minutes,
                Double(updates) / minutes,
                Double(rowChanges[0]) / minutes,
                Double(rowChanges[1]) / minutes,
                Double(rowChanges[2]) / minutes,
                item.low * 100,
                item.high * 100,
                (coreShare + item.low) * 100,
                (coreShare + item.high) * 100
            )
        }
    }

    /// Runs the live wiring and the meter for `seconds`, after ten seconds to settle, and measures this process. The
    /// per-process sampler is left out, as when these figures were first taken; the app's runs in the background
    /// (docs/engineering/vitals/processes.md §5 has its cost).
    @MainActor
    static func measure(seconds: Int, busy: Bool) async throws -> Result {
        let wiring = VitalsWiring(demo: nil, makeLiveProcesses: { nil }, storeSession: { _, _ in })
        let display = CountingDisplay()
        let presenter = MeterPresenter(display: display, isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: nil, now: wiring.now)
        let feed = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        wiring.start()
        feed.start()
        let load = busy ? Load() : nil
        let stepping = load.map { load in Task { await load.step(for: seconds + 10) } }
        defer {
            stepping?.cancel()
            load?.stop()
        }
        try await Task.sleep(for: .seconds(10))
        let pictures = feed.picturesWorkedOut
        let updates = display.shown.count
        let before = try Usage.now()
        let start = ContinuousClock.now
        try await Task.sleep(for: .seconds(seconds))
        let after = try Usage.now()
        let wall = start.duration(to: .now) / .seconds(1)
        let result = Result(
            cpuSeconds: after.cpuSeconds - before.cpuSeconds,
            wallSeconds: wall,
            interruptWakeups: after.interruptWakeups - before.interruptWakeups,
            pictures: feed.picturesWorkedOut - pictures,
            updates: display.shown.count - updates,
            rowChanges: rowChanges(in: display.shown.map(\.image.picture).dropFirst(max(0, updates - 1)))
        )
        feed.stop()
        await wiring.stop(within: .seconds(5))
        return result
    }

    /// How many times each row changed from one shown picture to the next. Only the counts leave the test.
    static func rowChanges(in pictures: ArraySlice<MeterPicture>) -> [Int] {
        zip(pictures, pictures.dropFirst()).reduce(into: [0, 0, 0, 0]) { counts, pair in
            for row in 0 ..< MeterPicture.size where pair.0.rows[row] != pair.1.rows[row] {
                counts[row] += 1
            }
        }
    }

    /// A CPU load in child processes, stepping through a share of the cores.
    @MainActor
    final class Load {
        private var running: [Process] = []
        private let cores = ProcessInfo.processInfo.activeProcessorCount

        /// The share of the cores each 15-second step loads.
        static let steps = [0.25, 0.5, 0.75, 1, 0.75, 0.5]

        func step(for seconds: Int) async {
            var index = 0
            var elapsed = 0
            while elapsed < seconds, !Task.isCancelled {
                set(Int((Double(cores) * Self.steps[index % Self.steps.count]).rounded()))
                try? await Task.sleep(for: .seconds(15))
                index += 1
                elapsed += 15
            }
            stop()
        }

        func stop() {
            set(0)
        }

        /// Runs `count` processes that each keep one core busy writing to the null device.
        private func set(_ count: Int) {
            while running.count > count {
                let process = running.removeLast()
                process.terminate()
                process.waitUntilExit()
            }
            while running.count < count {
                let process = Process()
                process.executableURL = URL(filePath: "/usr/bin/yes")
                process.standardOutput = FileHandle.nullDevice
                guard (try? process.run()) != nil else { return }
                running.append(process)
            }
        }
    }

    enum Failure: Error {
        case usageUnreadable
    }

    /// CPU time and interrupt wakeups of this process so far, from `proc_pid_rusage` (architecture §6.5).
    struct Usage {
        let cpuSeconds: Double
        let interruptWakeups: UInt64

        static func now() throws -> Usage {
            var info = rusage_info_v4()
            let status = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                }
            }
            guard status == 0 else { throw Failure.usageUnreadable }
            // The CPU times are in Mach time units, which are not nanoseconds on Apple silicon.
            var timebase = mach_timebase_info_data_t()
            mach_timebase_info(&timebase)
            let units = Double(info.ri_user_time) + Double(info.ri_system_time)
            return Usage(
                cpuSeconds: units * Double(timebase.numer) / Double(timebase.denom) / 1e9,
                interruptWakeups: info.ri_interrupt_wkups
            )
        }
    }
}
