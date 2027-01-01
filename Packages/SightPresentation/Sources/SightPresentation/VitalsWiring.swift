// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// Demo mode's vitals as the app passes them in: the provider and its clock's "now", and history and per-process
/// figures when demo mode has them. `SightPresentation` does not import demo mode.
public struct DemoVitalsInput: Sendable {
    /// The demo provider (`DemoSession.vitals`).
    public let provider: any VitalsProvider

    /// The demo clock's time (`DemoSession.clock.now`).
    public let now: @Sendable () -> Date

    /// Demo mode's history older than the hour (`DemoSession.history`), or `nil` for none: history is then closed.
    public let history: (any VitalsHistoryProvider)?

    /// Demo mode's per-process figures (`DemoSession.processUsage`), or `nil` for none: the lists are left out.
    public let processes: (any ProcessUsageProvider)?

    /// Makes the input from demo mode's provider and clock, and its history and per-process figures if it has them.
    public init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        history: (any VitalsHistoryProvider)? = nil,
        processes: (any ProcessUsageProvider)? = nil
    ) {
        self.provider = provider
        self.now = now
        self.history = history
        self.processes = processes
    }
}

/// The live per-process sampler as the wiring runs it: what the app reads, the loop that keeps it reading, and how it
/// lets go of what it read last.
public struct LiveProcesses: Sendable {
    /// Where per-process figures are read.
    public let provider: any ProcessUsageProvider

    /// Reads on schedule until its task is cancelled.
    public let run: @Sendable () async -> Void

    /// Lets go of the newest pass, when everything is erased (`VitalsWiring.erase(_:)`).
    public let forget: @Sendable () async -> Void

    /// Makes the three.
    public init(
        provider: any ProcessUsageProvider,
        run: @escaping @Sendable () async -> Void,
        forget: @escaping @Sendable () async -> Void
    ) {
        self.provider = provider
        self.run = run
        self.forget = forget
    }
}

/// Opens the vitals history store, feeds it from a provider until its task is cancelled, then closes it. It puts the
/// store in the handle once it is open, and takes it away before closing it. When the store cannot be opened, it says
/// so in the log and returns, and the app runs without history. The app passes it in: `SightPresentation` does not
/// import the store.
public typealias VitalsStoreSession = @Sendable (any VitalsProvider, VitalsHistoryHandle) async -> Void

/// Makes the app's vitals provider, its "now", the per-process provider and the history handle in one place, and runs
/// what goes with them.
///
/// **Live**, the twelve sources (`liveSources()`) on a `VitalsSampler` on the continuous clock, whose loop goes in a
/// task cancelled at `stop`; the per-process sampler (`liveProcesses()`), whose loop runs only while the main window's
/// System feed (`makeSystemFeed(board:range:)`) or Glance (`makeGlanceFeed(board:meter:)`) is open, each counted as
/// an owner, and stops when the last lets it go; "now" is the Mac's clock; and the history store, opened off
/// the main actor, fed from the sampler and published in `history`. **Demo mode** (docs/decisions.md #41) takes the
/// provider, "now", history and per-process figures it is given and nothing else: it makes no source, runs no sampler
/// and opens no store. The source factory, the process factory and the store session are closures, so demo mode never
/// calls them.
@MainActor
public final class VitalsWiring {
    /// Where vitals are read from: the sampler's readings, or demo mode's hour. It only reads, and is not the sampler
    /// itself: what erases the hour is `erase(_:)`.
    public let provider: any VitalsProvider

    /// The provider's "now": the Mac's clock live, the demo clock in demo mode.
    public let now: @Sendable () -> Date

    /// Where per-process figures are read from, or `nil` when there are none.
    public let processes: (any ProcessUsageProvider)?

    /// Where history older than the hour is read from, as the store session publishes it; closed in demo mode
    /// without history.
    public let history: VitalsHistoryHandle

    /// Whether this is demo mode.
    public let isDemo: Bool

    /// The live sources' names, made with them; `nil` in demo mode, whose list is its tables.
    private let liveSourceIDs: Set<MetricSourceID>?
    private let runSampler: (@Sendable () async -> Void)?
    private let eraseSampler: (@Sendable () async -> Void)?
    private let runProcesses: (@Sendable () async -> Void)?
    private let forgetProcesses: (@Sendable () async -> Void)?
    private let storeSession: VitalsStoreSession?
    private var tasks: [Task<Void, Never>] = []
    private var processTask: Task<Void, Never>?
    /// What keeps the per-process sampler running: each main window's System feed and each Glance feed, while open.
    private var processOwners: Set<Int> = []
    private var processOwnersMade = 0
    /// What was made here and keeps something of the sampler's hour: the meter's feed, and each main window's System
    /// and Now feeds. Glance's reads each second and finds by itself that what an open dropdown keeps is gone.
    var hourHolders = HourHolders()
    private var isStopped = false

    /// Makes the wiring: demo mode's when `demo` is given, otherwise live, with sources from `makeLiveSources`, the
    /// per-process sampler from `makeLiveProcesses` and history through `storeSession`.
    public init(
        demo: DemoVitalsInput?,
        makeLiveSources: () -> [any MetricSource] = VitalsWiring.liveSources,
        makeLiveProcesses: () -> LiveProcesses? = VitalsWiring.liveProcesses,
        liveNow: @escaping @Sendable () -> Date = { Date.now },
        storeSession: VitalsStoreSession? = nil
    ) {
        if let demo {
            provider = demo.provider
            now = demo.now
            processes = demo.processes
            history = VitalsHistoryHandle(demo.history.map { .open($0) } ?? .closed)
            isDemo = true
            liveSourceIDs = nil
            runSampler = nil
            eraseSampler = nil
            runProcesses = nil
            forgetProcesses = nil
            self.storeSession = nil
        } else {
            let sources = makeLiveSources()
            let sampler = VitalsSampler(sources: sources, clock: ContinuousClock())
            let live = makeLiveProcesses()
            provider = ReadingsOnly(source: sampler)
            now = liveNow
            processes = live?.provider
            history = VitalsHistoryHandle(.opening)
            isDemo = false
            liveSourceIDs = Set(sources.map(\.id))
            runSampler = { await sampler.run() }
            eraseSampler = { await sampler.eraseHistory() }
            runProcesses = live?.run
            forgetProcesses = live?.forget
            self.storeSession = storeSession
        }
    }

    /// The twelve live sources: CPU, memory, network, disk space, disk I/O, battery, power, and the five of the Mac's
    /// sensors: the GPU, the thermal state, the temperatures, the fans and the power of the parts of the chip.
    ///
    /// Making them asks macOS for nothing. The sampler first asks each of them when it runs, and the temperatures and
    /// the parts' power only once something that shows them can be seen (`MetricSource.isUsedOnlyWhileWatched`).
    public nonisolated static func liveSources() -> [any MetricSource] {
        [
            CPUSource(),
            MemorySource(),
            NetworkSource(),
            DiskSpaceSource(),
            DiskIOSource(),
            BatterySource(),
            PowerSource(),
            GPUSource(),
            ThermalSource(),
            TemperatureSource(),
            FanSource(),
            ComponentPowerSource(),
        ]
    }

    /// The live per-process sampler: this Mac's processes through `libproc`, on the continuous clock
    /// (docs/engineering/vitals/processes.md).
    public nonisolated static func liveProcesses() -> LiveProcesses? {
        let sampler = ProcessSampler<ContinuousClock>()
        return LiveProcesses(provider: sampler, run: { await sampler.run() }, forget: { await sampler.forget() })
    }

    /// The sources the provider has: a screen draws a panel for each of them and none for any other
    /// (docs/engineering/views.md §8.6 (c)). Live, the sources the wiring made, whether or not each has answered yet;
    /// in demo mode, its tables, which are complete at all times.
    public func sources() async -> Set<MetricSourceID> {
        if let liveSourceIDs {
            return liveSourceIDs
        }
        return await Set(provider.capabilities().keys)
    }

    /// Where the app keeps its database: a folder named for the app's bundle identifier in Application Support, and
    /// in it a file named for the product.
    public nonisolated static func storeLocation(inApplicationSupport folder: URL) -> URL {
        folder
            .appending(path: SightProduct.appBundleIdentifier, directoryHint: .isDirectory)
            .appending(path: SightProduct.shortName + ".sqlite", directoryHint: .notDirectory)
    }

    /// Starts the sampler and the store, live; in demo mode there is nothing to start. Each runs at utility priority,
    /// away from the main actor. Calling it again while they run does nothing. Once the store session has ended, opened
    /// or not, history is closed. The per-process sampler waits for the main window or Glance to open.
    public func start() {
        isStopped = false
        guard tasks.isEmpty else { return }
        if let runSampler {
            tasks.append(Task.detached(priority: .utility) { await runSampler() })
        }
        if let storeSession {
            let provider = provider
            let history = history
            tasks.append(Task.detached(priority: .utility) {
                await storeSession(provider, history)
                history.close()
            })
        }
    }

    /// Erases what is stored and what is in memory of the time before, in that order: the one door for "Delete
    /// everything" (docs/engineering/architecture.md §6.4).
    ///
    /// `store` erases the store, and this gives back its answer. Once it has returned, and not before, the hour goes
    /// that the sampler holds (`VitalsSampler.eraseHistory()`), and with it what the meter, System and Glance had of
    /// it, a System page out of sight too; the sampler goes on reading. The per-process sampler's newest pass goes as
    /// well: with neither the main window nor Glance open it can be hours old.
    ///
    /// The other way round, a page that reads both in between would draw the stored day again, with nothing to tell it
    /// afterwards. A `store` that throws has erased nothing (store.md §6), so nothing is erased here either. One that
    /// answers that old pages may remain in its files has erased the rows, and the hour goes too.
    ///
    /// Where the store did not open there is nothing to erase in it, and the hour is there all the same: the same
    /// door, with nothing to do for the store, `await wiring.erase {}`.
    ///
    /// In demo mode only `store` runs: that hour is made up.
    @discardableResult
    public func erase<Answer: Sendable, Failure: Error>(
        _ store: () async throws(Failure) -> Answer
    ) async throws(Failure) -> Answer {
        let answer = try await store()
        await eraseMemory()
        return answer
    }

    /// Forgets the hour and the newest per-process pass, and then tells what was made here and keeps something of them,
    /// so that whatever reads again on being told finds neither. Called by the door alone.
    private func eraseMemory() async {
        guard let eraseSampler else { return }
        await eraseSampler()
        await forgetProcesses?()
        hourHolders.tellErased()
    }

    /// The menu bar meter's feed, from this wiring's provider, claiming on `board` and shown through `presenter`. The
    /// app starts it once the wiring runs.
    public func makeMeterFeed<Display>(
        board: AttentionBoard,
        presenter: MeterPresenter<Display>
    ) -> MeterFeed<Display> {
        let feed = MeterFeed(provider: provider, now: now, presenter: presenter, board: board)
        hourHolders.add(feed)
        return feed
    }

    /// System's feed for a main window being made,from this wiring's provider, history and per-process provider. The
    /// feed holds the per-process sampler from now until it closes, so it reads every 2 seconds while a page that lists
    /// processes can be seen and every 30 otherwise; with neither the window nor Glance open nothing reads processes
    /// (vitals/processes.md §6).
    public func makeSystemFeed(board: AttentionBoard, range: SystemRange) -> SystemFeed {
        let owner = newProcessOwner()
        holdProcesses(for: owner)
        let feed = SystemFeed(
            provider: provider,
            now: now,
            sources: { [weak self] in await self?.sources() ?? [] },
            history: history,
            processes: processes,
            board: board,
            range: range,
            onClose: { [weak self] in self?.releaseProcesses(for: owner) }
        )
        hourHolders.add(feed)
        return feed
    }

    /// Glance's feed, from this wiring's provider and per-process provider, claiming on `board`. The per-process
    /// sampler runs while Glance is open, as it does while a main window is (vitals/processes.md §6). `agents` feeds
    /// what stands under the strip, and the header's sentence.
    public func makeGlanceFeed(
        board: AttentionBoard,
        meter: @escaping @MainActor () -> MeterPicture?,
        agents: GlanceActorsFeed
    ) -> GlanceFeed {
        makeGlanceFeed(board: board, meter: meter, agents: agents, refreshInterval: .seconds(1))
    }

    /// Glance's feed, built every `refreshInterval` while open: for tests and measurement.
    func makeGlanceFeed(
        board: AttentionBoard,
        meter: @escaping @MainActor () -> MeterPicture?,
        agents: GlanceActorsFeed = .unavailable(),
        refreshInterval: Duration
    ) -> GlanceFeed {
        let owner = newProcessOwner()
        return GlanceFeed(
            provider: provider,
            now: now,
            meter: meter,
            board: board,
            agents: agents,
            processes: processes,
            holdProcesses: { [weak self] hold in
                if hold {
                    self?.holdProcesses(for: owner)
                } else {
                    self?.releaseProcesses(for: owner)
                }
            },
            refreshInterval: refreshInterval
        )
    }

    /// Whether the per-process sampler's loop runs: for tests.
    var isReadingProcesses: Bool {
        processTask != nil
    }

    /// A name for one more thing that may keep the per-process sampler running.
    private func newProcessOwner() -> Int {
        processOwnersMade += 1
        return processOwnersMade
    }

    /// Keeps the per-process sampler running for an owner, starting it unless it runs or the wiring has stopped.
    /// Holding twice is holding once.
    func holdProcesses(for owner: Int) {
        guard !isStopped, runProcesses != nil else { return }
        processOwners.insert(owner)
        startProcesses()
    }

    /// Lets an owner's hold go, and stops the per-process sampler once no owner holds it. Letting go twice, or without
    /// a hold, changes nothing.
    func releaseProcesses(for owner: Int) {
        processOwners.remove(owner)
        if processOwners.isEmpty {
            stopProcesses()
        }
    }

    /// Starts the per-process sampler's loop at utility priority, away from the main actor, unless it runs or the
    /// wiring has stopped. Demo mode has none to start.
    func startProcesses() {
        guard processTask == nil, !isStopped, let runProcesses else { return }
        processTask = Task.detached(priority: .utility) { await runProcesses() }
    }

    /// Cancels the per-process sampler's loop: neither the main window nor Glance is open.
    private func stopProcesses() {
        processTask?.cancel()
        processTask = nil
    }

    /// Stops the sampler, the per-process sampler and the store, and waits until all have ended, the store closed, or
    /// until `limit` has passed, whichever comes first, so a read or a write that does not return cannot hold the app
    /// from quitting. Returns whether all ended in time.
    @discardableResult
    public func stop(within limit: Duration) async -> Bool {
        isStopped = true
        let running = tasks + (processTask.map { [$0] } ?? [])
        tasks = []
        processTask = nil
        processOwners = []
        guard !running.isEmpty else { return true }
        for task in running {
            task.cancel()
        }
        let (outcome, finish) = AsyncStream.makeStream(of: Bool.self)
        Task.detached {
            for task in running {
                await task.value
            }
            finish.yield(true)
        }
        let timer = Task.detached {
            guard await (try? Task.sleep(for: limit)) != nil else { return }
            finish.yield(false)
        }
        var ended = false
        for await value in outcome {
            ended = value
            break
        }
        timer.cancel()
        finish.finish()
        return ended
    }
}
