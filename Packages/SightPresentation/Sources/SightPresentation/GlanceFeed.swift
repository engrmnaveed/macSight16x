// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// Feeds Glance from a vitals provider while it is open (docs/engineering/views.md §6.4, §6.7): the strip, or a
/// metric's dropdown in its place.
///
/// **Routes.** Glance opens on the strip (`route`). `show(_:)` swaps it for a dropdown and `back()` swaps the strip
/// back; each builds the first model of the route it goes to before the swap, so neither the strip nor a dropdown is
/// ever shown empty, and the route left is shown until then. Then the route shown is built once every
/// `refreshInterval`, and only that route: the strip's tiles, or the dropdown's readings; while a first model is being
/// built the timer builds nothing, so a generation has one build at a time. Each change of route, and closing, starts
/// a new generation; a model built for a generation that has ended is not published, so a route that was left never
/// shows over the one come to. Closed, it builds nothing and holds no model.
///
/// **The strip's model.** Tiles from the provider (`GlanceReadings`), the menu bar's own picture, and the header's
/// sentence from the agents' feed (`agents`), which is told of an opening, of each build of the strip and of the
/// strip's going. A model equal to the one shown is not assigned again, so the view is not told.
///
/// **A dropdown's model** (`DropdownReadings`): its chart's lines from the sampler's hour, read once when it is shown
/// and then only what is new (`DropdownTails`); what it shows now from recent readings, judged by the attention board's
/// times; its top users from the per-process sampler's latest pass (`DropdownProcessList`). Nothing dated after the
/// model's "now" is used.
///
/// **What it claims** (`AttentionBoard`, for Glance): on the strip, its four tiles' sources: the meter's three, since
/// the meter claims none at its slower pace (`MeterPace`), and the battery, or disk space on a Mac without one. On a
/// dropdown, those still, so the strip it goes back to finds them read at their watched rule, the dropdown's own
/// sources, and the process list where it shows one (every dropdown but the network's); on closing, nothing. While
/// open it holds the per-process sampler (`holdProcesses`), so the claim that comes with a dropdown wakes it into a
/// pass with rates.
///
/// "Now" is the provider's clock: the Mac's live, the demo clock in demo mode.
@MainActor
@Observable
public final class GlanceFeed {
    private static var log: SightLog {
        SightLog(.presentation)
    }

    /// Where Glance is: the strip, or a metric's dropdown in its place.
    public enum Route: Sendable, Hashable {
        /// The strip of tiles.
        case strip
        /// A metric's dropdown.
        case dropdown(DropdownKind)
    }

    /// The route shown. It changes only once the first model of the route come to is built.
    public private(set) var route: Route = .strip

    /// What the strip shows, or `nil` while Glance is closed, before the first model, and while a dropdown shows.
    public internal(set) var model: GlanceVitalsModel?

    /// What stands under the strip, and what the header says.
    public let agents: GlanceActorsFeed

    /// What the dropdown shows, or `nil` while the strip shows and while Glance is closed.
    public private(set) var dropdown: MetricDropdown?

    /// What Glance shows: the model of the route shown, or `nil` while Glance is closed and before the first model.
    public var content: GlanceContent? {
        switch route {
        case .strip: model.map(GlanceContent.strip)
        case .dropdown: dropdown.map(GlanceContent.dropdown)
        }
    }

    /// Whether Glance is open.
    public private(set) var isOpen = false

    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let meter: @MainActor () -> MeterPicture?
    @ObservationIgnored private let processes: (any ProcessUsageProvider)?
    @ObservationIgnored private let claimOnBoard: @MainActor (AttentionBoard.Claim) -> Void
    @ObservationIgnored private let watchOf: (@MainActor (MetricSourceID) -> MeterWatch)?
    @ObservationIgnored private let holdProcesses: @MainActor (Bool) -> Void
    @ObservationIgnored private let refreshInterval: Duration
    @ObservationIgnored private var openedAt: Date?
    @ObservationIgnored private var task: Task<Void, Never>?

    /// The route asked for last: the one shown, or the one whose first model is being built.
    @ObservationIgnored private var target: Route = .strip
    /// Counts changes of route, openings and closings: a model built in an earlier one is not published.
    @ObservationIgnored private var generation = 0
    /// The generation whose first model `show(_:)` or `back()` is building, until that build ends: the timer builds
    /// nothing meanwhile, so one generation has one build at a time.
    @ObservationIgnored private var firstBuild: Int?
    @ObservationIgnored private var claimed = AttentionBoard.Claim.none
    /// What the strip claims: the sources of its first three tiles, which are the meter's, and once its model has been
    /// built the fourth tile's.
    @ObservationIgnored private var stripSources = MeterSources.all
    /// The shown dropdown's chart lines.
    @ObservationIgnored private var tails: DropdownTails?
    /// The last list made, and from what: a pass is ranked once, not at every build.
    @ObservationIgnored private var lastList: (key: ListKey, list: Observed<ProcessList>)?

    /// How many models of each route were built, and how many differed from the one before: for tests and
    /// measurement.
    @ObservationIgnored private(set) var modelsBuilt = 0
    @ObservationIgnored private(set) var modelChanges = 0
    @ObservationIgnored private(set) var dropdownsBuilt = 0
    @ObservationIgnored private(set) var dropdownsPublished = 0

    /// What a list was made from.
    private struct ListKey: Equatable {
        let pass: Date
        let kind: DropdownKind
        let cores: Observed<Int>
    }

    /// Makes a feed that claims on the attention board, as the app does (`VitalsWiring.makeGlanceFeed`).
    ///
    /// - Parameters:
    ///   - provider: Where vitals are read from.
    ///   - now: The provider's clock.
    ///   - meter: The menu bar meter's picture, for the header (`MeterPresenter.picture`); `nil` draws it unlit.
    ///   - board: Where Glance claims what it shows, and whose times say since when a source is watched.
    ///   - agents: What feeds the agents under the strip and the header's sentence.
    ///   - processes: Where per-process figures are read, or `nil` when there are none.
    ///   - holdProcesses: Keeps the per-process sampler running (`true`, as Glance opens) or lets it go (`false`).
    ///   - refreshInterval: How often the route shown is built while Glance is open.
    public convenience init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        meter: @escaping @MainActor () -> MeterPicture?,
        board: AttentionBoard,
        agents: GlanceActorsFeed,
        processes: (any ProcessUsageProvider)?,
        holdProcesses: @escaping @MainActor (Bool) -> Void,
        refreshInterval: Duration = .seconds(1)
    ) {
        self.init(
            provider: provider,
            now: now,
            meter: meter,
            agents: agents,
            processes: processes,
            claim: { [weak board] in board?.claim($0, for: .glance) },
            watchOf: { [weak board] in board?.watch(of: [$0]) ?? .background },
            holdProcesses: holdProcesses,
            refreshInterval: refreshInterval
        )
    }

    /// Makes a feed that asks for the sources it shows through `watch`, with no per-process figures and no agents, for
    /// the strip's tests: the app claims on the board. A dropdown's readings are then judged as the strip's are, as
    /// watched since Glance opened.
    convenience init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        meter: @escaping @MainActor () -> MeterPicture?,
        watch: @escaping @MainActor (Set<MetricSourceID>) -> Void,
        refreshInterval: Duration = .seconds(1)
    ) {
        self.init(
            provider: provider,
            now: now,
            meter: meter,
            agents: .unavailable(),
            processes: nil,
            claim: { watch($0.sources) },
            watchOf: nil,
            holdProcesses: { _ in },
            refreshInterval: refreshInterval
        )
    }

    private init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        meter: @escaping @MainActor () -> MeterPicture?,
        agents: GlanceActorsFeed,
        processes: (any ProcessUsageProvider)?,
        claim: @escaping @MainActor (AttentionBoard.Claim) -> Void,
        watchOf: (@MainActor (MetricSourceID) -> MeterWatch)?,
        holdProcesses: @escaping @MainActor (Bool) -> Void,
        refreshInterval: Duration
    ) {
        self.provider = provider
        self.now = now
        self.meter = meter
        self.agents = agents
        self.processes = processes
        claimOnBoard = claim
        self.watchOf = watchOf
        self.holdProcesses = holdProcesses
        self.refreshInterval = refreshInterval
        agents.onRead = { [weak self] in self?.sayStatusAgain() }
    }

    // MARK: - Opening, closing and routes

    /// Opens on the strip: holds the per-process sampler, builds the first model, then builds the route shown every
    /// `refreshInterval` until `close()`. Returns once the first model is built, so the panel can show with it. The
    /// app opens with `open(while:)`.
    func open() async {
        guard !isOpen else { return }
        isOpen = true
        openedAt = now()
        target = .strip
        route = .strip
        generation += 1
        holdProcesses(true)
        agents.open()
        await refresh()
        guard isOpen, task == nil else { return }
        let interval = refreshInterval
        task = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, let feed = self else { return }
                await feed.refresh()
            }
        }
    }

    /// Closes: stops building, lets go of every model and what was read, withdraws its claim and lets the per-process
    /// sampler go. Glance opens on the strip again.
    public func close() {
        guard isOpen else { return }
        isOpen = false
        generation += 1
        task?.cancel()
        task = nil
        openedAt = nil
        target = .strip
        route = .strip
        firstBuild = nil
        model = nil
        dropdown = nil
        tails = nil
        lastList = nil
        agents.close()
        claim(.none)
        holdProcesses(false)
    }

    /// Shows a metric's dropdown in the strip's place, or in another dropdown's: claims its sources, and the process
    /// list where it shows one, at once, keeping the strip's own sources, builds its first model, then swaps.
    /// Returns once swapped, or once the route was left meanwhile; called again for a dropdown already asked for, it
    /// returns at once, though that dropdown's first model may still be being built and the route still the one
    /// before. A caller follows `route`, not the return.
    public func show(_ kind: DropdownKind) async {
        guard isOpen, target != .dropdown(kind) else { return }
        target = .dropdown(kind)
        generation += 1
        let current = generation
        firstBuild = current
        claim(kind.claim(keeping: stripSources))
        Self.log.debug("Glance route: a dropdown")
        await buildDropdown(kind, generation: current)
        if firstBuild == current {
            firstBuild = nil
        }
    }

    /// Goes back to the strip: gives the strip its claim again at once, builds its first model, then swaps. Returns
    /// once swapped, or once the route was left meanwhile.
    public func back() async {
        guard isOpen, target != .strip else { return }
        target = .strip
        generation += 1
        let current = generation
        firstBuild = current
        claim(AttentionBoard.Claim(sources: stripSources))
        Self.log.debug("Glance route: the strip")
        await buildStrip(generation: current)
        if firstBuild == current {
            firstBuild = nil
        }
    }

    /// Builds the route shown, from the provider now, while open and while no route's first model is being built,
    /// whichever way the route changes. Once that build ends the route shown is the one asked for.
    func refresh() async {
        guard isOpen, firstBuild == nil else { return }
        switch route {
        case .strip: await buildStrip(generation: generation)
        case let .dropdown(kind): await buildDropdown(kind, generation: generation)
        }
    }
}

// MARK: - Building

extension GlanceFeed {
    /// Builds the strip's model, and swaps to the strip if a dropdown shows.
    private func buildStrip(generation current: Int) async {
        guard let openedAt else { return }
        let readings = await GlanceReadings.read(from: provider, now: now, openedAt: openedAt)
        // Closed, or the route changed, while it read: this model is not the one to show.
        guard isOpen, generation == current else { return }
        stripSources = MeterSources.all.union([readings.fourthSource])
        claim(AttentionBoard.Claim(sources: stripSources))
        agents.show(readings.connectivity)
        let next = GlanceVitalsModel(
            status: agents.status,
            meter: meter() ?? MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0),
            tiles: readings.tiles,
            now: readings.now
        )
        modelsBuilt += 1
        let swapping = route != .strip
        guard swapping || next != model else { return }
        model = next
        modelChanges += 1
        if swapping {
            route = .strip
            dropdown = nil
            tails = nil
        }
    }

    /// Builds a dropdown's model: its lines' hour when it is not shown yet, what is new otherwise. Swaps to it if it is
    /// not shown.
    private func buildDropdown(_ kind: DropdownKind, generation current: Int) async {
        let time = now()
        let capabilities = await provider.capabilities()
        let kept = route == .dropdown(kind) ? tails.flatMap { $0.kind == kind ? $0 : nil } : nil
        let updated = await kept?.updated(from: provider, now: time)
        let lines = if let updated {
            updated
        } else {
            await DropdownTails.hour(of: kind, from: provider, now: time)
        }
        let topUsers = await topUsers(kind, at: time)
        guard isOpen, generation == current else { return }
        let sinceOpened = MeterWatch(isWatched: true, since: openedAt)
        let readings = DropdownReadings(
            provider: provider,
            now: time,
            capabilities: capabilities,
            watches: Dictionary(uniqueKeysWithValues: kind.sources.map { ($0, watchOf?($0) ?? sinceOpened) }),
            tails: lines,
            topUsers: topUsers.list,
            topUsersTime: topUsers.time
        )
        let next = await readings.model()
        // Closed, or the route changed, while it read: this model is not the one to show.
        guard isOpen, generation == current else { return }
        dropdownsBuilt += 1
        tails = lines
        let swapping = route != .dropdown(kind)
        guard swapping || next != dropdown else { return }
        dropdown = next
        dropdownsPublished += 1
        if swapping {
            route = .dropdown(kind)
            model = nil
            agents.hide()
        }
    }

    /// A dropdown's top users from the latest pass, made again only when the pass, the dropdown or the core count
    /// changes; not reported when the pass does not stand for now; unavailable with no per-process figures, and for a
    /// dropdown that lists none, whose pass is not read. With a list, the time of its pass, which its bars compare at
    /// (views.md §6.10).
    private func topUsers(_ kind: DropdownKind, at time: Date) async -> (list: Observed<ProcessList>, time: Date?) {
        guard let processes, kind.topUsersMeasure != nil else { return (.unknown(.notCovered), nil) }
        guard let pass = await processes.latest(), DropdownProcessList.standsForNow(pass, at: time) else {
            return (.unknown(.notReported), nil)
        }
        return await (list(kind, from: pass), pass.time)
    }

    /// The list made from a pass, or the one made last when it was made from the same pass, dropdown and core count.
    private func list(_ kind: DropdownKind, from pass: ProcessSnapshot) async -> Observed<ProcessList> {
        let cores: Observed<Int> = switch kind {
        case .cpu:
            switch await provider.facts(CPUFacts.self) {
            case let .known(facts): facts.logicalCores
            case let .unknown(reason): .unknown(reason)
            }
        case .memory, .network, .disk, .battery:
            .unknown(.notCovered)
        }
        let key = ListKey(pass: pass.time, kind: kind, cores: cores)
        if let lastList, lastList.key == key {
            return lastList.list
        }
        let list = DropdownProcessList.made(kind, from: pass, cores: cores)
        lastList = (key, list)
        return list
    }

    private func claim(_ claim: AttentionBoard.Claim) {
        guard claim != claimed else { return }
        claimed = claim
        claimOnBoard(claim)
        let (count, processes) = (claim.sources.count, claim.processes)
        Self.log.debug("Glance claims sources: \(count, privacy: .public), processes: \(processes, privacy: .public)")
    }
}
