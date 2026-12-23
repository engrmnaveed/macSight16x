// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Measures Glance's dropdowns against NFR-1, as the app runs them: the live wiring's sampler with all its sources,
/// the meter's feed with a counting display, and Glance's feed building the route shown once a second, with the
/// per-process sampler running while Glance is open. One run with Glance closed (the meter alone), one on the strip,
/// and one on each dropdown. It reads this Mac's vitals and records only costs, counts and times. It runs only when
/// asked for, in a release build:
///
///     SIGHT_MEASURE=dropdown swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPresentation --filter DropdownCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run (600 by default) and `SIGHT_MEASURE_ROUNDS` the timed builds of
/// the second test (300 by default). The per-process sampler is System's stand-in (`SyntheticProcesses`): the same 700
/// processes in 150 apps, on the sampler's rule, so the lists are made at the real rate without reading this Mac's
/// processes; the pass itself costs what docs/engineering/vitals/processes.md §5 measured, to be added. Drawing is not
/// measured: this package has no interface framework (`DropdownRenderCostTests` in SightUI). The figures in
/// docs/engineering/views.md §6.4 come from these tests.
@Suite(.serialized, .enabled(if: DropdownCostRun.isRequested))
@MainActor
struct DropdownCostTests {
    @Test func `an open Glance on a dropdown with the live sampler, measured`() async throws {
        let seconds = DropdownCostRun.seconds
        let closed = try await DropdownCostRun.measure(seconds: seconds, route: nil)
        let strip = try await DropdownCostRun.measure(seconds: seconds, route: .strip)
        var dropdowns: [(kind: DropdownKind, result: DropdownCostRun.Result)] = []
        for kind in DropdownKind.allCases {
            try await dropdowns.append((kind, DropdownCostRun.measure(seconds: seconds, route: .dropdown(kind))))
        }
        let sources = VitalsWiring.liveSources().count
        print("Dropdown cost: \(sources) live sources, the meter's watched, the per-process stand-in; "
            + "\(seconds) s per run")
        print("| Run | Share of one core | Interrupt wakeups per second | Models built per minute |"
            + " Models published per minute | Build time, mean | Build time, 99th percentile | Build time, longest |")
        print("|---|---|---|---|---|---|---|---|")
        print(closed.row("Glance closed (the meter alone)"))
        print(strip.row("Glance open on the strip"))
        for (kind, result) in dropdowns {
            print(result.row("Glance open on the \(kind.rawValue) dropdown"))
            #expect(result.coreShare > 0)
        }
    }

    /// The feed's own work, timed without the live sampler: an hour of one-second readings in a scripted provider, a
    /// pass of 700 processes in 150 apps a second, and each dropdown shown (its hour read) and then built once a
    /// second.
    @Test func `a dropdown's first model and its builds, timed`() async {
        for kind in DropdownKind.allCases {
            let (first, builds) = await DropdownCostRun.timings(of: kind)
            print("Dropdown feed, release build, scripted provider (its own reads and recording included)")
            print(SystemCostRun.timing("The \(kind.rawValue) dropdown shown: its hour read, the first model", first))
            print(SystemCostRun.timing(
                "The \(kind.rawValue) dropdown built: what is new read, a new pass ranked",
                builds
            ))
            #expect(!builds.isEmpty)
        }
    }
}

enum DropdownCostRun {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "dropdown"
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 600
    }

    static var rounds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_ROUNDS"].flatMap(Int.init) ?? 300
    }

    struct Result {
        let cpuSeconds: Double
        let wallSeconds: Double
        let interruptWakeups: UInt64
        let built: Int
        let published: Int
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
                Double(published) / minutes,
                mean * 1000,
                percentile * 1000,
                (sorted.last ?? 0) * 1000
            )
        }
    }

    /// Runs the live wiring, the meter and, unless `route` is `nil`, Glance open on that route, for `seconds` after
    /// ten seconds to settle, and measures this process. Glance's route is built once a second, as its feed does, and
    /// each build is timed.
    @MainActor
    static func measure(seconds: Int, route: GlanceFeed.Route?) async throws -> Result {
        let wiring = SystemCostRun.liveWiring()
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        // Its own loop is replaced by the one below, which sleeps and builds as the feed's does and times each build.
        let glance = wiring.makeGlanceFeed(board: board, meter: { presenter.picture }, refreshInterval: .seconds(86400))
        wiring.start()
        meter.start()
        if let route {
            await glance.open()
            if case let .dropdown(kind) = route {
                await glance.show(kind)
            }
        }
        var buildTimes: [Double] = []
        let clock = ContinuousClock()
        // Closed, nothing of Glance runs: the process only sleeps here, as the app does.
        let run = { (until: ContinuousClock.Instant, timed: Bool) async throws in
            guard route != nil else {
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
        let built = glance.modelsBuilt + glance.dropdownsBuilt
        let published = glance.modelChanges + glance.dropdownsPublished
        let before = try MeterCostRun.Usage.now()
        let start = clock.now
        try await run(start.advanced(by: .seconds(seconds)), true)
        let after = try MeterCostRun.Usage.now()
        let result = Result(
            cpuSeconds: after.cpuSeconds - before.cpuSeconds,
            wallSeconds: start.duration(to: clock.now) / .seconds(1),
            interruptWakeups: after.interruptWakeups - before.interruptWakeups,
            built: glance.modelsBuilt + glance.dropdownsBuilt - built,
            published: glance.modelChanges + glance.dropdownsPublished - published,
            buildTimes: buildTimes
        )
        glance.close()
        meter.stop()
        await wiring.stop(within: .seconds(5))
        return result
    }

    /// A pass of 700 processes in 150 apps at a time, as `SyntheticProcesses` publishes it.
    static func pass(at time: Date) -> ProcessSnapshot {
        let apps = (0 ..< 150).map { SystemSnapshots.app("App \($0)") }
        let groups = (0 ..< 700).reduce(into: [[ProcessUsage]](repeating: [], count: 150)) { groups, index in
            let process = SystemSnapshots.process(
                Int32(1000 + index),
                "process \(index)",
                app: apps[index % 150],
                cpu: .known(Double(index % 37) / 100)
            )
            groups[index % 150].append(process)
        }
        return SystemSnapshots.snapshot(groups, at: time)
    }

    /// A dropdown shown 20 times, each reading its hour, then built once a second for `rounds` seconds, each second's
    /// readings recorded and a new pass published first; each in seconds.
    @MainActor
    static func timings(of kind: DropdownKind) async -> (first: [Double], builds: [Double]) {
        let clock = ContinuousClock()
        let world = await DropdownFeedTests.world(first: -3599)
        let template = pass(at: DropdownFeedTests.now)
        let publish = { (time: Date) in
            await world.processes.publish(ProcessSnapshot(
                time: time,
                scope: template.scope,
                coverage: template.coverage,
                processes: template.processes,
                groups: template.groups,
                unattributedCPU: template.unattributedCPU
            ))
        }
        await publish(DropdownFeedTests.now)
        await world.feed.open()
        var first: [Double] = []
        for _ in 0 ..< 20 {
            await world.feed.back()
            let began = clock.now
            await world.feed.show(kind)
            first.append(began.duration(to: clock.now) / .seconds(1))
        }
        var builds: [Double] = []
        for second in 1 ... rounds {
            let time = DropdownFeedTests.now.addingTimeInterval(Double(second))
            await world.provider.record(DropdownFeedTests.samples(from: second, to: second))
            await publish(time)
            world.clock.set(time.addingTimeInterval(0.5))
            let began = clock.now
            await world.feed.refresh()
            builds.append(began.duration(to: clock.now) / .seconds(1))
        }
        world.feed.close()
        return (first, builds)
    }
}
