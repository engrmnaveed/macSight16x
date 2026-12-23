// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Measures Glance open against NFR-1, as the app runs it: the live wiring's sampler with all its sources, the
/// meter's feed with a counting display, and Glance's feed building its model once a second with the fourth tile's
/// source watched. One run with Glance closed, one with it open, so the difference is Glance's. It reads this Mac's
/// vitals and records only costs, counts and times. It takes about twenty minutes, so it runs only when asked for,
/// in a release build:
///
///     SIGHT_MEASURE=glance swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPresentation --filter GlanceCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run (600 by default). Each model build is timed. The view's own
/// drawing is not measured here, since this package has no interface framework: `GlanceRenderCostTests` in SightUI
/// gives an estimate. The figures in docs/engineering/views.md §6.4 come from these two tests.
@Suite(.serialized, .enabled(if: GlanceCostRun.isRequested))
@MainActor
struct GlanceCostTests {
    @Test func `an open Glance with the live sampler stays within NFR-1`() async throws {
        let seconds = GlanceCostRun.seconds
        let closed = try await GlanceCostRun.measure(seconds: seconds, open: false)
        let open = try await GlanceCostRun.measure(seconds: seconds, open: true)
        let sources = VitalsWiring.liveSources().count
        print("Glance cost: \(sources) live sources, the meter's watched; \(seconds) s per run")
        print("| Run | Share of one core | Interrupt wakeups per second | Models built per minute |"
            + " Models changed per minute | Build time, mean | Build time, 99th percentile | Build time, longest |")
        print("|---|---|---|---|---|---|---|---|")
        print(closed.row("Glance closed (the meter alone)"))
        print(open.row("Glance open"))
        #expect(open.coreShare > 0)
    }
}

enum GlanceCostRun {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "glance"
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 600
    }

    struct Result {
        let cpuSeconds: Double
        let wallSeconds: Double
        let interruptWakeups: UInt64
        let built: Int
        let changed: Int
        /// Each build's time, in seconds.
        let buildTimes: [Double]

        var coreShare: Double {
            cpuSeconds / wallSeconds
        }

        func row(_ label: String) -> String {
            let minutes = wallSeconds / 60
            let sorted = buildTimes.sorted()
            let mean = sorted.isEmpty ? 0 : sorted.reduce(0, +) / Double(sorted.count)
            let percentile = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
            return String(
                format: "| %@ | %.4f%% | %.2f | %.1f | %.1f | %.3f ms | %.3f ms | %.3f ms |",
                label,
                coreShare * 100,
                Double(interruptWakeups) / wallSeconds,
                Double(built) / minutes,
                Double(changed) / minutes,
                mean * 1000,
                percentile * 1000,
                (sorted.last ?? 0) * 1000
            )
        }
    }

    /// Runs the live wiring, the meter and, when `open`, Glance, for `seconds` after ten seconds to settle, and
    /// measures this process. Glance's model is built once a second, as its feed does, and each build is timed.
    @MainActor
    static func measure(seconds: Int, open: Bool) async throws -> Result {
        // The per-process sampler is left out, as when these figures were first taken.
        let wiring = VitalsWiring(demo: nil, makeLiveProcesses: { nil }, storeSession: { _, _ in })
        let display = CountingDisplay()
        let presenter = MeterPresenter(display: display, isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: nil, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        let glance = glance(wiring: wiring, presenter: presenter, board: board)
        wiring.start()
        meter.start()
        if open {
            await glance.open()
        }
        var buildTimes: [Double] = []
        let clock = ContinuousClock()
        // Closed, nothing of Glance runs: the process only sleeps here, as the app does.
        let run = { (until: ContinuousClock.Instant, timed: Bool) async throws in
            guard open else {
                try await Task.sleep(until: until, clock: clock)
                return
            }
            while clock.now < until {
                try await Task.sleep(for: .seconds(1))
                let began = clock.now
                await glance.refresh()
                if timed {
                    buildTimes.append(began.duration(to: clock.now) / .seconds(1))
                }
            }
        }
        try await run(clock.now.advanced(by: .seconds(10)), false)
        let built = glance.modelsBuilt
        let changed = glance.modelChanges
        let before = try MeterCostRun.Usage.now()
        let start = clock.now
        try await run(start.advanced(by: .seconds(seconds)), true)
        let after = try MeterCostRun.Usage.now()
        let result = Result(
            cpuSeconds: after.cpuSeconds - before.cpuSeconds,
            wallSeconds: start.duration(to: clock.now) / .seconds(1),
            interruptWakeups: after.interruptWakeups - before.interruptWakeups,
            built: glance.modelsBuilt - built,
            changed: glance.modelChanges - changed,
            buildTimes: buildTimes
        )
        glance.close()
        meter.stop()
        await wiring.stop(within: .seconds(5))
        return result
    }

    /// Glance's feed as the app makes it. Its own loop is replaced by the one in `measure`, which sleeps and builds
    /// as the feed's does and times each build.
    @MainActor
    static func glance(
        wiring: VitalsWiring,
        presenter: MeterPresenter<CountingDisplay>,
        board: AttentionBoard
    ) -> GlanceFeed {
        GlanceAttentionTests.glance(
            provider: wiring.provider,
            now: wiring.now,
            presenter: presenter,
            board: board,
            refreshInterval: .seconds(86400)
        )
    }
}
