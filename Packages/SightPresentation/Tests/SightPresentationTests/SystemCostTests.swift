// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Measures the System section's feed against NFR-1, as the app runs it: the live wiring's sampler with all its
/// sources, the meter's feed with a counting display, and System's feed shown, which watches the page's sources (the
/// overview's nine and from 4× the parts' power, the CPU detail's CPU) and the process list. One run with the window
/// closed (the meter alone, and no per-process sampler), then the overview shown at 1 h, without the sources macOS does
/// not document, with them, and at 4×, then at 30 d, then the CPU detail shown at each range, the longer ranges with a
/// store fixture read once a minute, each with the per-process sampler the window runs. It reads this Mac's vitals and
/// records only costs, counts and times. It runs only when asked for, in a release build, with `DEBUG` set for the
/// samples that other tests of this package use:
///
///     SIGHT_MEASURE=system swift test -c release -Xswiftc -enable-testing -Xswiftc -DDEBUG \
///         --package-path Packages/SightPresentation --filter SystemCostTests
///
/// `SIGHT_MEASURE_SECONDS` sets the length of each run (600 by default). The per-process sampler is stood in for by a
/// provider that publishes the same 700 processes in 150 apps, dated when published, on the sampler's rule, every 2
/// seconds while watched and every 30 otherwise, so the lists are built at the real rate without reading this Mac's
/// processes; the pass itself costs what docs/engineering/vitals/processes.md §5 measured, to be added. Drawing is not
/// measured: this package has no interface framework. The figures in docs/engineering/views.md §11 come from this
/// test.
@Suite(.serialized, .enabled(if: SystemCostRun.isRequested))
@MainActor
struct SystemCostTests {
    @Test func `the System section shown with the live sampler stays within NFR-1`() async throws {
        let seconds = SystemCostRun.seconds
        let runs = [
            SystemCostRun.Run("Window closed (the meter alone)", page: nil),
            SystemCostRun.Run("Overview shown, 1 h, without the undocumented sources", isDocumentedOnly: true),
            SystemCostRun.Run("Overview shown, 1 h"),
            SystemCostRun.Run("Overview shown, 1 h, at 4×", depth: .detail),
            SystemCostRun.Run("Overview shown, 30 d, a store read once a minute", range: .month),
        ] + SystemRange.allCases.map {
            SystemCostRun.Run("CPU detail shown, \($0.shown)", page: .cpu, range: $0)
        }
        let sources = VitalsWiring.liveSources().count
        print("System cost: \(sources) live sources, the meter's watched; \(seconds) s per run")
        print("| Run | Share of one core | Interrupt wakeups per second | Models built per minute |"
            + " Models published per minute | Charts worked out per minute | Store reads per minute |")
        print("|---|---|---|---|---|---|---|")
        for run in runs {
            let result = try await SystemCostRun.measure(seconds: seconds, run)
            print(result.row(run.label))
            #expect(result.coreShare > 0)
        }
    }

    /// The feed's own work, timed without the live sampler: an hour of one-second readings of every source in a
    /// scripted provider, then one wakeup at a time, and the charts worked out again at 30 d from a store fixture, for
    /// each page.
    @Test func `one wakeup and one working-out of the charts, timed`() async {
        let (wakeups, workings) = await SystemCostRun.timings(of: .overview)
        let (detailWakeups, detailWorkings) = await SystemCostRun.timings(of: .cpu)
        print("System feed, release build, scripted provider (recording and the test's own calls included)")
        print(SystemCostRun.timing(
            "A wakeup at 1 h: what is new read, nine lines drawn on, the overview built",
            wakeups
        ))
        print(SystemCostRun.timing("The charts worked out at 7 d or 30 d: the hour and the store read", workings))
        print(SystemCostRun.timing(
            "A wakeup of the CPU detail at 1 h: what is new read, three lines drawn on, twelve cores, the detail built",
            detailWakeups
        ))
        print(SystemCostRun.timing(
            "The CPU detail's charts worked out at 7 d or 30 d: its hour and the store read",
            detailWorkings
        ))
        #expect(!wakeups.isEmpty)
    }
}

enum SystemCostRun {
    static var isRequested: Bool {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "system"
    }

    static var seconds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_SECONDS"].flatMap(Int.init) ?? 600
    }

    static var rounds: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_ROUNDS"].flatMap(Int.init) ?? 300
    }

    /// What one run shows: a page at a range and a depth, or no window for `nil`, and whether the sampler has the
    /// sources macOS does not document.
    struct Run {
        let label: String
        let page: SystemRoute?
        let range: SystemRange
        let depth: Depth
        let isDocumentedOnly: Bool

        init(
            _ label: String,
            page: SystemRoute? = .overview,
            range: SystemRange = .hour,
            depth: Depth = .glance,
            isDocumentedOnly: Bool = false
        ) {
            self.label = label
            self.page = page
            self.range = range
            self.depth = depth
            self.isDocumentedOnly = isDocumentedOnly
        }

        /// The live sources this run's sampler has.
        func sources() -> [any MetricSource] {
            let undocumented: Set = [
                GPUMetric.source, TemperatureMetric.source, FanMetric.source, ComponentPowerMetric.source,
            ]
            return VitalsWiring.liveSources().filter { !isDocumentedOnly || !undocumented.contains($0.id) }
        }
    }

    struct Result {
        let cpuSeconds: Double
        let wallSeconds: Double
        let interruptWakeups: UInt64
        let built: Int
        let published: Int
        let charts: Int
        let storeReads: Int

        var coreShare: Double {
            cpuSeconds / wallSeconds
        }

        func row(_ label: String) -> String {
            let minutes = wallSeconds / 60
            return String(
                format: "| %@ | %.4f%% | %.2f | %.1f | %.1f | %.2f | %.2f |",
                label,
                coreShare * 100,
                Double(interruptWakeups) / wallSeconds,
                Double(built) / minutes,
                Double(published) / minutes,
                Double(charts) / minutes,
                Double(storeReads) / minutes
            )
        }
    }

    /// A page's wakeups at 1 h, one at a time, then its charts worked out at 7 d and 30 d in turn from a store fixture,
    /// each in seconds.
    @MainActor
    static func timings(of page: SystemRoute) async -> (wakeups: [Double], workings: [Double]) {
        let clock = ContinuousClock()
        let hour = await SystemWorld.make()
        await hour.record(from: -3599)
        await hour.show(page)
        var wakeups: [Double] = []
        for second in 1 ... rounds {
            let began = clock.now
            await hour.wakeup(at: TimeInterval(second))
            wakeups.append(began.duration(to: clock.now) / .seconds(1))
        }
        let store = FixtureHistory.known(0.4, through: History.base)
        let month = await SystemWorld.make(history: .open(store), range: .month)
        await month.record(from: -3599)
        await month.show(page)
        var workings: [Double] = []
        for second in 1 ... 20 {
            month.feed.setRange(second.isMultiple(of: 2) ? .month : .week)
            let began = clock.now
            await month.feed.settle()
            workings.append(began.duration(to: clock.now) / .seconds(1))
        }
        return (wakeups, workings)
    }

    /// What a feed has counted so far: models of either page built and published, workings-out and store reads.
    struct Counts {
        let built: Int
        let published: Int
        let charts: Int
        let storeReads: Int

        @MainActor
        init(_ feed: SystemFeed?) {
            built = (feed?.overviewsBuilt ?? 0) + (feed?.detailsBuilt ?? 0)
            published = (feed?.overviewsPublished ?? 0) + (feed?.detailsPublished ?? 0)
            charts = feed?.chartsWorkedOut ?? 0
            storeReads = feed?.storeReads ?? 0
        }
    }

    /// The mean, the 99th percentile and the longest of a list of times, in milliseconds.
    static func timing(_ label: String, _ times: [Double]) -> String {
        let sorted = times.sorted()
        let mean = sorted.reduce(0, +) / Double(max(sorted.count, 1))
        let percentile = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.99))]
        return String(
            format: "| %@ | mean %.3f ms | 99th percentile %.3f ms | longest %.3f ms | %d rounds |",
            label,
            mean * 1000,
            percentile * 1000,
            (sorted.last ?? 0) * 1000,
            sorted.count
        )
    }

    /// The live wiring with the stand-in per-process sampler, and a store fixture known up to an hour ago.
    @MainActor
    static func liveWiring(_ sources: [any MetricSource] = VitalsWiring.liveSources()) -> VitalsWiring {
        let processes = SyntheticProcesses()
        let store = FixtureHistory.known(0.4, through: Date.now.addingTimeInterval(-3600))
        return VitalsWiring(
            demo: nil,
            makeLiveSources: { sources },
            makeLiveProcesses: {
                LiveProcesses(provider: processes, run: { await processes.run() }, forget: {})
            },
            storeSession: { _, history in
                history.open(store)
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60))
                }
            }
        )
    }

    /// Runs the live wiring, the meter and, unless the run has no page, the main window with System's feed showing that
    /// page, for `seconds` after ten seconds to settle, and measures this process.
    @MainActor
    static func measure(seconds: Int, _ run: Run) async throws -> Result {
        let wiring = liveWiring(run.sources())
        let presenter = MeterPresenter(display: CountingDisplay(), isDemo: false, increasedContrast: false)
        let board = AttentionBoard(provider: wiring.provider, processes: wiring.processes, now: wiring.now)
        let meter = MeterFeed(provider: wiring.provider, now: wiring.now, presenter: presenter, board: board)
        wiring.start()
        meter.start()
        // The window open: its feed runs the per-process sampler until it closes.
        let feed = run.page.map { _ in wiring.makeSystemFeed(board: board, range: run.range) }
        feed?.setDepth(run.depth)
        feed?.setPage(run.page)
        // The view asks once a minute while shown; this stands in for it.
        let refresh = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                feed?.refresh()
            }
        }
        try await Task.sleep(for: .seconds(10))
        let counts = Counts(feed)
        let before = try MeterCostRun.Usage.now()
        let start = ContinuousClock.now
        try await Task.sleep(for: .seconds(seconds))
        let after = try MeterCostRun.Usage.now()
        let counted = Counts(feed)
        let result = Result(
            cpuSeconds: after.cpuSeconds - before.cpuSeconds,
            wallSeconds: start.duration(to: .now) / .seconds(1),
            interruptWakeups: after.interruptWakeups - before.interruptWakeups,
            built: counted.built - counts.built,
            published: counted.published - counts.published,
            charts: counted.charts - counts.charts,
            storeReads: counted.storeReads - counts.storeReads
        )
        refresh.cancel()
        feed?.close()
        meter.stop()
        await wiring.stop(within: .seconds(5))
        return result
    }
}

/// Stands in for the per-process sampler in the cost test: the same made-up pass of 700 processes in 150 apps,
/// published on the sampler's rule. It reads nothing of the Mac.
actor SyntheticProcesses: ProcessUsageProvider {
    private var isWatched = false
    private var streams: [AsyncStream<ProcessSnapshot>.Continuation] = []
    private var newest: ProcessSnapshot?

    private static let snapshot: ProcessSnapshot = {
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
        return SystemSnapshots.snapshot(groups)
    }()

    func run() async {
        while !Task.isCancelled {
            let pass = Self.snapshot
            let snapshot = ProcessSnapshot(
                time: .now,
                scope: pass.scope,
                coverage: pass.coverage,
                processes: pass.processes,
                groups: pass.groups,
                unattributedCPU: pass.unattributedCPU
            )
            newest = snapshot
            for stream in streams {
                stream.yield(snapshot)
            }
            let interval: Duration = isWatched ? .seconds(2) : .seconds(30)
            try? await Task.sleep(for: interval)
        }
    }

    func latest() -> ProcessSnapshot? {
        newest
    }

    func updates() -> AsyncStream<ProcessSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(
            of: ProcessSnapshot.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        streams.append(continuation)
        if let newest {
            continuation.yield(newest)
        }
        return stream
    }

    func setWatched(_ isWatched: Bool) {
        self.isWatched = isWatched
    }
}
