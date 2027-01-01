// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightUI
import SightVitals

/// Feeds the main window's System section, its overview (B16) and its CPU detail (B17), from the sampler, the history
/// store and the per-process sampler, in live mode and in demo mode (docs/engineering/views.md §11).
///
/// A round reads the sampler's hour when shown and when the charts are due, and just new points in between.
/// A process pass normally joins the next wakeup. Hiding keeps the model unless the hour was erased.
@MainActor
@Observable
public final class SystemFeed {
    /// What the overview shows, or `nil` before the first one and once closed.
    public private(set) var overview: SystemOverview?

    /// What the CPU detail shows, or `nil` before the first one and once closed.
    public private(set) var cpuDetail: CPUDetail?

    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored private let sources: @MainActor () async -> Set<MetricSourceID>
    @ObservationIgnored private let history: VitalsHistoryHandle
    @ObservationIgnored private let processes: (any ProcessUsageProvider)?
    @ObservationIgnored let board: AttentionBoard
    @ObservationIgnored private let onClose: @MainActor () -> Void

    @ObservationIgnored private var range: SystemRange
    @ObservationIgnored private(set) var depth = Depth.glance
    @ObservationIgnored private(set) var page: SystemRoute?
    /// The page whose model the feed holds, even when hidden.
    @ObservationIgnored private var lastSeen: SystemRoute?
    /// Counts what ends the round under way: the page hidden or left, and the hour erased. Such a round is dropped.
    @ObservationIgnored var epoch = 0
    /// Whether the hour was erased since the model shown was made: such a model is not kept to show again.
    @ObservationIgnored var isFromBeforeErase = false
    /// When the hour was last erased. A look dated after now begins again once (`watches(of:at:)`).
    @ObservationIgnored var erasedAt: Date?
    @ObservationIgnored var adjustedWatches: [MetricSourceID: (original: Date, start: Date)] = [:]
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    @ObservationIgnored private var sourceList: Set<MetricSourceID> = []
    @ObservationIgnored var wakeups = MeterWakeups(sources: SystemRoute.overview.wakeupSources, available: [])
    @ObservationIgnored private(set) var tails = SystemTails()
    @ObservationIgnored let charts = SystemChartKeeper()
    @ObservationIgnored private var snapshot: ProcessSnapshot?
    /// Whether the newest pass is in no round's lists yet.
    @ObservationIgnored private var passIsWaiting = false
    /// The pass in the model on screen. A round can rank a newer one and put off publishing for history.
    @ObservationIgnored private var shownPass: Date?
    @ObservationIgnored private var lists: SystemProcessLists?

    @ObservationIgnored private var pending: Work = []
    @ObservationIgnored private(set) var isBeginning = false
    @ObservationIgnored private var workers: [SystemRoute: Task<Void, Never>] = [:]
    @ObservationIgnored private var waiters: [(awaitsHistory: Bool, waiter: AsyncStream<Void>.Continuation)] = []

    /// How many overviews and CPU details were built, and how many were published (differed from the one shown): for
    /// tests and measurement, as `chartsWorkedOut` and `storeReads` are.
    @ObservationIgnored private(set) var overviewsBuilt = 0
    @ObservationIgnored private(set) var overviewsPublished = 0
    @ObservationIgnored private(set) var detailsBuilt = 0
    @ObservationIgnored private(set) var detailsPublished = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - provider: Where vitals are read from.
    ///   - now: The provider's clock, which is "now": the Mac's live, the demo clock in demo mode.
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
        charts.onAnswer = { [weak self] in self?.request(.history) }
    }

    // MARK: - What the window tells it

    /// Claims what the visible page shows. The window draws before telling the feed, so a page left behind
    /// must let go of its model at once. Passing `nil` withdraws the claim and stops the work.
    public func setPage(_ page: SystemRoute?) {
        let previous = self.page
        self.page = page
        board.claim(SystemPresence.claim(for: page, at: depth), for: .window)
        if let page, let left = lastSeen, left != page {
            letGo(of: left)
        }
        lastSeen = page ?? lastSeen
        guard page != previous else { return }
        if let previous {
            stop(previous)
        }
        if let page {
            start(page)
        }
    }

    /// Takes the toolbar's range, which every chart of both pages shares.
    public func setRange(_ range: SystemRange) {
        guard range != self.range else { return }
        self.range = range
        request(.charts)
    }

    /// Takes System's depth, which both pages share: from 4× the overview claims the power of the chip's parts too.
    public func setDepth(_ depth: Depth) {
        let previous = self.depth
        self.depth = depth
        guard let page, page.sources(at: depth) != page.sources(at: previous) else { return }
        board.claim(SystemPresence.claim(for: page, at: depth), for: .window)
        request(.newReadings)
    }

    /// The view asks once a minute so the words stay current even when the sampler stops.
    public func refresh() {
        request(.charts)
    }

    /// Stops, withdraws the claim and lets go of both pages' models and everything read: the window closed.
    public func close() {
        setPage(nil)
        lastSeen = nil
        letGoOfAll()
        onClose()
    }

    /// Returns once the feed is idle: its first model after coming into sight is built, no work is waiting and, unless
    /// told not to wait for it, no answer of the store is awaited; or once the waiting task is cancelled, by a limit.
    func settle(awaitingHistory: Bool = true) async {
        guard !isIdle(awaitingHistory: awaitingHistory) else { return }
        let idle = AsyncStream<Void> { waiters.append((awaitingHistory, $0)) }
        for await _ in idle {}
    }

    private func isIdle(awaitingHistory: Bool) -> Bool {
        !isBeginning && worker == nil && pending.isEmpty && !(awaitingHistory && charts.isReadingStore)
    }

    /// A page owns its sampler work until the last lookup returns, even if the provider ignores cancellation.
    /// On a return visit, wait for that lookup. The other page can start at once.
    private func start(_ page: SystemRoute) {
        isBeginning = true
        guard workers[page] == nil else { return }
        workers[page] = Task { [weak self, sources, provider, processes] in
            defer { self?.finished(page) }
            guard !Task.isCancelled else { return }
            let list = await sources()
            guard !Task.isCancelled else { return }
            let updates = await provider.updates()
            guard !Task.isCancelled else { return }
            let capabilities = await provider.capabilities()
            guard !Task.isCancelled else { return }
            let newest = await processes?.latest()
            guard !Task.isCancelled else { return }
            let snapshots = await processes?.updates()
            guard !Task.isCancelled, let self else { return }
            sourceList = list
            snapshot = newest ?? snapshot
            let available = Set(capabilities.filter(\.value.isAvailable).keys)
            wakeups = MeterWakeups(sources: page.wakeupSources, available: available)
            listen(updates, snapshots)
            isBeginning = false
            passIsWaiting = true
            pending = .charts
        }
    }

    private func stop(_ page: SystemRoute) {
        epoch += 1
        for task in tasks {
            task.cancel()
        }
        tasks = []
        workers[page]?.cancel()
        charts.reset()
        if isFromBeforeErase {
            letGoOfAll()
        }
        pending = []
        isBeginning = false
        resumeIfIdle()
    }

    private func listen(_ updates: AsyncStream<VitalsUpdate>, _ snapshots: AsyncStream<ProcessSnapshot>?) {
        tasks.append(Task { [weak self] in
            for await update in updates {
                guard !Task.isCancelled else { return }
                self?.take(update)
            }
        })
        if let snapshots {
            lists = lists ?? .notReadYet
            tasks.append(Task { [weak self] in
                for await snapshot in snapshots {
                    guard !Task.isCancelled else { return }
                    self?.take(snapshot)
                }
            })
        } else {
            lists = nil
        }
    }

    /// Takes one pass of the per-process sampler. It waits for the next round, usually the next wakeup's within a
    /// second, so it needs no model of its own; whichever round comes first makes the lists from it. It asks for one at
    /// once when it should not wait: the lists made last do not stand for now, as before the first pass; no source is
    /// read every second, so no wakeup is coming; or the pass before it waits still, as when the sampler has stalled.
    func take(_ snapshot: ProcessSnapshot) {
        guard snapshot.time != self.snapshot?.time else { return }
        let anotherWaits = self.snapshot?.time != shownPass
        self.snapshot = snapshot
        passIsWaiting = true
        let listsStand = lists?.shown(at: now()).time != nil
        if !listsStand || wakeups.expected.isEmpty || anotherWaits {
            request(.lists)
        }
    }

    /// Lets go of a page's model, which the window then cannot draw: the person left that page.
    private func letGo(of page: SystemRoute) {
        shownPass = nil
        switch page {
        case .overview: overview = nil
        case .cpu: cpuDetail = nil
        }
    }

    /// Lets go of both pages' models and of everything read for them.
    func letGoOfAll() {
        overview = nil
        cpuDetail = nil
        tails = SystemTails()
        snapshot = nil
        shownPass = nil
        lists = nil
        isFromBeforeErase = false
    }

    /// Only the work of the page in sight counts towards idle.
    var worker: Task<Void, Never>? {
        page.flatMap { workers[$0] }
    }

    /// A task for a page left and revisited can still be returning from a cancelled lookup.
    private func finished(_ page: SystemRoute) {
        workers[page] = nil
        guard self.page == page else { return }
        if isBeginning {
            start(page)
        } else if !pending.isEmpty {
            request(pending)
        } else {
            resumeIfIdle()
        }
    }

    func request(_ work: Work) {
        guard let page, !isBeginning else { return }
        pending.formUnion(work)
        guard worker == nil else { return }
        workers[page] = Task { [weak self] in
            while !Task.isCancelled, let round = self?.nextRound(page) {
                await round()
            }
            self?.finished(page)
        }
    }

    private func resumeIfIdle() {
        for entry in waiters where isIdle(awaitingHistory: entry.awaitsHistory) {
            entry.waiter.finish()
        }
        waiters.removeAll { isIdle(awaitingHistory: $0.awaitsHistory) }
    }
}

// MARK: - One round

extension SystemFeed {
    /// Take the pass with "now". Keep the inputs, never the feed, across a provider call.
    private func nextRound(_ page: SystemRoute) -> (@MainActor () async -> Void)? {
        let work = pending
        // A change of range can drop the model. Keep an urgent pass due until a model reaches the page.
        pending.formIntersection(.lists)
        guard !work.isEmpty, work != .history || charts.hasAnswer else { return nil }
        let time = now()
        let begun = epoch
        let takesPass = passIsWaiting
        let range = ChartRange(range)
        let due = work.contains(.charts) || charts.areDue(range: range, now: time, history: history)
        return { [weak self, provider, processes, snapshot, tails, lists, charts, history] in
            let (read, chartsDue) = await tails.read(page.lines, from: provider, now: time, due: due)
            guard !Task.isCancelled else { return }
            let available = await provider.capabilities()
            guard !Task.isCancelled else { return }
            var made = lists
            if takesPass {
                made = processes == nil ? nil : await SystemProcessLists.made(from: snapshot, provider: provider)
            }
            guard !Task.isCancelled, self?.epoch == begun else { return }
            if self?.snapshot?.time == snapshot?.time {
                self?.passIsWaiting = false
            }
            self?.tails = read
            self?.lists = made
            guard let readings = self?.readings(page, at: time, range: range, capabilities: available) else { return }
            let publishes = await charts.bringUpToDate(
                readings,
                tails: read,
                history: history,
                isDue: chartsDue,
                mustPublish: work.mustPublish,
                onlyHistory: work == .history
            )
            guard publishes, self?.epoch == begun else { return }
            let lines = charts.lines(readings, tails: read)
            switch page {
            case .overview:
                let next = await readings.overview(lines: lines)
                self?.publish(next, from: readings, epoch: begun)
            case .cpu:
                let next = await readings.cpuDetail(lines: lines)
                self?.publish(next, from: readings, epoch: begun)
            }
        }
    }

    private func readings(
        _ page: SystemRoute,
        at time: Date,
        range: ChartRange,
        capabilities: [MetricSourceID: SourceCapabilities]
    ) -> SystemReadings? {
        // A range selected during the sampler calls has its own round waiting. Ask only for that range.
        guard ChartRange(self.range) == range else { return nil }
        return SystemReadings(
            provider: provider,
            now: time,
            range: range,
            sources: sourceList,
            capabilities: capabilities,
            watches: watches(of: page.sources(at: depth), at: time),
            lists: lists?.shown(at: time),
            showsPartPower: page.showsPartPower(at: depth)
        )
    }

    private func publish(_ next: SystemOverview, from readings: SystemReadings, epoch begun: Int) {
        guard shows(readings, epoch: begun) else { return }
        overviewsBuilt += 1
        guard next != overview else { return }
        overview = next
        overviewsPublished += 1
    }

    private func publish(_ next: CPUDetail, from readings: SystemReadings, epoch begun: Int) {
        guard shows(readings, epoch: begun) else { return }
        detailsBuilt += 1
        guard next != cpuDetail else { return }
        cpuDetail = next
        detailsPublished += 1
    }

    /// A round must still belong to this page, hour and range before its pass counts as shown.
    private func shows(_ readings: SystemReadings, epoch begun: Int) -> Bool {
        guard begun == epoch, ChartRange(range) == readings.range else { return false }
        shownPass = readings.lists?.time
        if !passIsWaiting {
            pending.remove(.lists)
        }
        isFromBeforeErase = false
        return true
    }
}
