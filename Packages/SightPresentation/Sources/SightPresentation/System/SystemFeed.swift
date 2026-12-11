// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightUI
import SightVitals

/// Feeds the main window's System section (B16) from the sampler, the history store and the per-process sampler, in
/// live mode and in demo mode (docs/engineering/views.md §10).
///
/// **When it works.** Only while a System page can be seen (`setPage(_:)`, from `SystemPresence`): it then claims the
/// page's sources and the process list on the attention board, reads the hour and the store, and publishes a first
/// overview at once; then a new one once per sampler wakeup, at each pass of the per-process sampler, when the range
/// changes, and when the view asks (`refresh()`, once a minute, so "now" and the words move on when nothing is read).
/// Hidden, it withdraws its claim, stops listening and builds nothing, and keeps the last overview to show again;
/// closed (`close()`), it lets go of everything.
///
/// **What it reads when.** The sampler's hour of each chart line once when shown and whenever the charts are worked
/// out, and what is new at each wakeup in between. The charts (`SystemChart`) are worked out, the store read for them,
/// when shown, when the range changes, when the store opens or closes, at each refresh, at the first wakeup 59 seconds
/// or more after the last time, and whenever "now" is earlier than the last time or the sampler has dropped readings
/// it held (the Mac's clock was set back), so a chart's note is never older than a minute while the page is shown.
/// Between those, the hour's chart takes each new reading as read, as working it out again would draw it; when it
/// cannot, as when its tail first reaches the window's start, the charts are worked out again. A longer range's is
/// redrawn as it was worked out. An overview uses no reading dated after its own "now".
///
/// "Now" is the provider's clock: the Mac's live, the demo clock in demo mode.
@MainActor
@Observable
public final class SystemFeed {
    /// What the overview shows, or `nil` before the first one and once closed.
    public private(set) var overview: SystemOverview?

    /// The sources whose reads make a wakeup: those read every second while watched. Disk space (every 10 seconds) and
    /// the battery (every 5) are read on their own rules and come in at the next wakeup.
    static let wakeupSources: Set<MetricSourceID> = [
        CPUFacts.source, MemoryFacts.source, NetworkMetrics.source, DiskIOMetrics.source,
    ]

    /// What a round of work does.
    struct Work: OptionSet, Sendable {
        let rawValue: Int
        /// Read what the sampler recorded since the last round, and publish.
        static let newReadings = Work(rawValue: 1)
        /// Read the hour and the store, and work the charts out again.
        static let charts = Work(rawValue: 2)
        /// Make the lists from the newest per-process snapshot.
        static let lists = Work(rawValue: 4)
    }

    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let sources: @MainActor () async -> Set<MetricSourceID>
    @ObservationIgnored private let history: VitalsHistoryHandle
    @ObservationIgnored private let processes: (any ProcessUsageProvider)?
    @ObservationIgnored private let board: AttentionBoard
    @ObservationIgnored private let onClose: @MainActor () -> Void

    @ObservationIgnored private var range: SystemRange
    @ObservationIgnored private(set) var page: SystemRoute?
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    @ObservationIgnored private var sourceList: Set<MetricSourceID> = []
    @ObservationIgnored private var wakeups = MeterWakeups(sources: SystemFeed.wakeupSources, available: [])
    @ObservationIgnored private var tails = SystemTails()
    @ObservationIgnored private var charts = SystemCharts()
    @ObservationIgnored private var snapshot: ProcessSnapshot?
    @ObservationIgnored private var lists: SystemProcessLists?

    @ObservationIgnored private var pending: Work = []
    @ObservationIgnored private var isBeginning = false
    @ObservationIgnored private var isWorking = false
    @ObservationIgnored private var waiters: [CheckedContinuation<Void, Never>] = []

    /// How many overviews were built, how many were published (differed from the one shown), how often the charts
    /// were worked out and the store read: for tests and measurement.
    @ObservationIgnored private(set) var overviewsBuilt = 0
    @ObservationIgnored private(set) var overviewsPublished = 0
    @ObservationIgnored private(set) var chartsWorkedOut = 0
    @ObservationIgnored private(set) var storeReads = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - provider: Where vitals are read from.
    ///   - now: The provider's clock.
    ///   - sources: The provider's list of sources (`VitalsWiring.sources()`): a panel for each, none for any other.
    ///   - history: Where history older than the hour is read (`VitalsWiring.history`).
    ///   - processes: Where per-process figures are read, or `nil` when there are none: the lists are left out.
    ///   - board: Where the page claims what it shows while it can be seen.
    ///   - range: The range the charts start at.
    ///   - onClose: What to do once it closes, such as stopping what reads for it alone.
    public init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        sources: @escaping @MainActor () async -> Set<MetricSourceID>,
        history: VitalsHistoryHandle,
        processes: (any ProcessUsageProvider)?,
        board: AttentionBoard,
        range: SystemRange = .hour,
        onClose: @escaping @MainActor () -> Void = {}
    ) {
        self.provider = provider
        self.now = now
        self.sources = sources
        self.history = history
        self.processes = processes
        self.board = board
        self.range = range
        self.onClose = onClose
    }

    // MARK: - What the window tells it

    /// Takes the System page that can be seen now, or `nil` when none can: claims what it shows and starts work when it
    /// comes into sight, withdraws the claim and stops when it goes.
    public func setPage(_ page: SystemRoute?) {
        let wasShown = self.page != nil
        self.page = page
        board.claim(SystemPresence.claim(for: page), for: .window)
        if page != nil, !wasShown {
            start()
        } else if page == nil, wasShown {
            stop()
        }
    }

    /// Takes the toolbar's range, which every chart shares. The toolbar's `SystemRange` becomes the charts'
    /// `ChartRange` in one place: `ChartRange.init(_:)`.
    public func setRange(_ range: SystemRange) {
        guard range != self.range else { return }
        self.range = range
        request(.charts)
    }

    /// Works the charts out again and publishes with a newer "now": the view asks once a minute while it is shown
    /// (`SystemOverviewView.onRefresh`), so its words move on and no chart's note grows older than a minute, whether
    /// or not the sampler wakes.
    public func refresh() {
        request(.charts)
    }

    /// Stops, withdraws the claim and lets go of the overview and everything read: the window closed.
    public func close() {
        setPage(nil)
        overview = nil
        tails = SystemTails()
        charts = SystemCharts()
        snapshot = nil
        lists = nil
        onClose()
    }

    /// Returns once the feed is idle: its first overview after coming into sight is built, and no work is waiting.
    func settle() async {
        guard !isIdle else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    // MARK: - Running

    private var isIdle: Bool {
        !isBeginning && !isWorking && pending.isEmpty
    }

    private func start() {
        session += 1
        let current = session
        isBeginning = true
        tasks.append(Task { await self.run(session: current) })
    }

    private func stop() {
        session += 1
        for task in tasks {
            task.cancel()
        }
        tasks = []
        pending = []
        isBeginning = false
        resumeIfIdle()
    }

    /// Runs until the page goes out of sight: begins, then takes each update from the sampler.
    private func run(session current: Int) async {
        guard let updates = await begin(session: current) else { return }
        for await update in updates {
            guard !Task.isCancelled, current == session else { return }
            take(update)
        }
    }

    /// Learns the provider's sources, subscribes to its updates and to the per-process snapshots, and asks for the
    /// first overview. Returns the updates, or `nil` when the page went out of sight meanwhile.
    func begin(session current: Int) async -> AsyncStream<VitalsUpdate>? {
        let list = await sources()
        let updates = await provider.updates()
        let capabilities = await provider.capabilities()
        // The newest pass, read here so the first overview has it, subject to its age; the stream starts with it too.
        let newest = await processes?.latest()
        let snapshots = await processes?.updates()
        guard current == session else { return nil }
        sourceList = list
        snapshot = newest ?? snapshot
        wakeups = MeterWakeups(
            sources: Self.wakeupSources,
            available: Set(capabilities.filter(\.value.isAvailable).keys)
        )
        if let snapshots {
            lists = lists ?? .notReadYet
            tasks.append(Task {
                for await snapshot in snapshots {
                    guard !Task.isCancelled, current == self.session else { return }
                    guard snapshot.time != self.snapshot?.time else { continue }
                    self.snapshot = snapshot
                    self.request(.lists)
                }
            })
        } else {
            lists = nil
        }
        request([.charts, .lists])
        isBeginning = false
        return updates
    }

    /// Takes one update from the sampler: a completed wakeup, or a change of what a shown source can tell, asks for a
    /// new overview.
    func take(_ update: VitalsUpdate) {
        if wakeups.take(update) {
            request(.newReadings)
            return
        }
        switch update {
        case let .capabilitiesChanged(source, _), let .factsChanged(source):
            if SystemPresence.overviewSources.contains(source) {
                request(.newReadings)
            }
        case let .sampled(sample):
            // A source on its own rule makes a wakeup only when no source read every second can.
            if wakeups.expected.isEmpty, SystemPresence.overviewSources.contains(sample.source) {
                request(.newReadings)
            }
        case .missed:
            break
        }
    }

    private func request(_ work: Work) {
        guard page != nil else { return }
        pending.formUnion(work)
        guard !isWorking else { return }
        Task { await self.work() }
    }

    /// Does what is asked, one round at a time, until nothing is.
    private func work() async {
        guard !isWorking else { return }
        isWorking = true
        while !pending.isEmpty, page != nil {
            let work = pending
            pending = []
            await perform(work, session: session)
        }
        pending = page == nil ? [] : pending
        isWorking = false
        resumeIfIdle()
    }

    private func resumeIfIdle() {
        guard isIdle else { return }
        let waiting = waiters
        waiters = []
        for waiter in waiting {
            waiter.resume()
        }
    }

    // MARK: - One round

    private func perform(_ work: Work, session current: Int) async {
        let time = now()
        // The pass taken with "now": one that comes while this round reads is the next round's.
        let snapshot = snapshot
        let range = ChartRange(range)
        var chartsDue = work.contains(.charts)
            || charts.areDue(range: range, now: time, generation: history.current.generation)
        if !chartsDue, let updated = await tails.updated(from: provider, now: time) {
            tails = updated
        } else {
            // The sampler dropped points it held (the Mac's clock was set back): the hour, and the charts, again.
            chartsDue = true
            tails = await SystemTails.hour(from: provider, now: time)
        }
        let capabilities = await provider.capabilities()
        if work.contains(.lists) {
            await makeLists(from: snapshot)
        }
        guard current == session else { return }
        let readings = SystemReadings(
            provider: provider,
            now: time,
            range: range,
            sources: sourceList,
            capabilities: capabilities,
            watches: Dictionary(uniqueKeysWithValues: SystemPresence.overviewSources
                .map { ($0, board.watch(of: [$0])) }),
            lists: lists?.shown(at: time)
        )
        // A chart that the readings since cannot be added to as a working-out would draw them: all again.
        chartsDue = chartsDue || !charts.stitch(readings, tails: tails)
        if chartsDue {
            let (worked, readStore) = await SystemCharts.workedOut(readings, tails: tails, history: history)
            charts = worked
            chartsWorkedOut += 1
            storeReads += readStore ? 1 : 0
        } else {
            charts = charts.reworkingStale(readings, tails: tails)
        }
        guard current == session else { return }
        let next = await readings.overview(lines: charts.lines(readings, tails: tails))
        // Hidden, closed or given another range meanwhile: this overview is not the one to show.
        guard current == session, page != nil, ChartRange(self.range) == range else { return }
        overviewsBuilt += 1
        guard next != overview else { return }
        overview = next
        overviewsPublished += 1
    }

    /// The lists from a pass, CPU divided by the core count; not read yet before the first.
    private func makeLists(from snapshot: ProcessSnapshot?) async {
        guard processes != nil else {
            lists = nil
            return
        }
        guard let snapshot else {
            lists = .notReadYet
            return
        }
        let cores: Observed<Int> = switch await provider.facts(CPUFacts.self) {
        case let .known(facts): facts.logicalCores
        case let .unknown(reason): .unknown(reason)
        }
        lists = SystemProcessLists(snapshot: snapshot, cores: cores)
    }
}
