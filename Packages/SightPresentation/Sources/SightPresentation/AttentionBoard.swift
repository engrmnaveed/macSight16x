// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The one place the app tells the samplers what someone is looking at (docs/engineering/views.md §11).
///
/// Each consumer that shows fresh values claims what it shows while it can be seen: the menu bar meter its three
/// sources, or nothing at its slower pace (`MeterFeed`); Glance its four tiles' sources, and while a dropdown shows
/// the dropdown's own too, and the process list where it has one (`GlanceFeed`); the main window's System section its
/// page's sources and the process list (`SystemPresence.claim(for:)`), and its Now section its four tiles' sources
/// (`NowFeed`); the window's pages of connections, connections (`SystemPresence.connectionsClaim`); and the first run's
/// second screen the same four tiles (`FirstRunFeed`). The board tells the vitals provider the union, the per-process
/// provider whether any claim asks for processes, and whoever looks at connections whether any asks for those
/// (`tellConnections(to:)`). While the displays sleep or the person's session is switched out, nobody can see any of
/// them, so nothing is watched whatever is claimed (`MeterVisibility`).
///
/// A change is told in a task of its own, at once: the sampler reads a newly watched source at its next whole second,
/// and a released one at its next slot of the slower rule (architecture §6.3). Changes made before that task runs are
/// told as one, the latest; the providers are told one change at a time and only when what is wanted differs from what
/// they were last told. The board keeps when each source was last set to be watched, so a reading taken before then is
/// judged at the slower interval (`watch(of:)`).
@MainActor
public final class AttentionBoard {
    private static var log: SightLog {
        SightLog(.presentation)
    }

    /// Who claims: the things that show fresh values.
    public enum Consumer: String, Sendable, Hashable, CaseIterable {
        /// The menu bar meter.
        case meter
        /// Glance, while it is open.
        case glance
        /// The main window's System section, while it can be seen.
        case window
        /// The main window's Now section, while it can be seen: its four tiles. Apart from `window` too.
        case now
        /// The main window's pages that show connections, while one can be seen. Apart from `window`, whose claim the
        /// System section makes and takes back by itself.
        case connections
        /// The first run's window, while the screen with the vitals can be seen: its four tiles.
        case firstRun
    }

    /// What one consumer shows while it can be seen: the sources it reads, and whether it lists processes or
    /// connections.
    public struct Claim: Sendable, Hashable {
        /// The sources whose values it shows.
        public var sources: Set<MetricSourceID>

        /// Whether it shows a list of processes.
        public var processes: Bool

        /// Whether it shows connections that have to be looked at often.
        public var connections: Bool

        /// Makes a claim.
        public init(sources: Set<MetricSourceID> = [], processes: Bool = false, connections: Bool = false) {
            self.sources = sources
            self.processes = processes
            self.connections = connections
        }

        /// A claim of nothing.
        public static let none = Claim()
    }

    /// What the providers are told: the vitals sources watched, and whether processes are.
    public struct Attention: Sendable, Equatable {
        /// The vitals sources watched.
        public var vitals: VitalsAttention

        /// Whether a list of processes is watched.
        public var processes: Bool

        /// Makes an attention.
        public init(vitals: VitalsAttention, processes: Bool = false) {
            self.vitals = vitals
            self.processes = processes
        }

        /// Nothing watched.
        public static let background = Attention(vitals: .background)
    }

    private let provider: any VitalsProvider
    private let processes: (any ProcessUsageProvider)?
    private let now: @Sendable () -> Date

    /// Whether the displays are awake and the person's session is active.
    public private(set) var visibility = MeterVisibility()

    private var claims: [Consumer: Claim] = [:]

    /// Tells whoever looks at connections, apart from the providers.
    private let connections = ConnectionWatch()

    /// What the providers were last told, or `nil` before the first time.
    public private(set) var applied: Attention?

    /// What the per-process provider was last told. It starts unwatched, so it is told only of a change.
    private var processesApplied = false

    /// When each watched source was last set to be watched, on the provider's clock.
    private var since: [MetricSourceID: Date] = [:]

    private var isApplying = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// Makes a board that tells `provider` and `processes`, with "now" from the provider's clock.
    public init(
        provider: any VitalsProvider,
        processes: (any ProcessUsageProvider)?,
        now: @escaping @Sendable () -> Date
    ) {
        self.provider = provider
        self.processes = processes
        self.now = now
    }

    /// What the providers are to be told now: the union of the claims while they can be seen, nothing otherwise.
    public var wanted: Attention {
        guard visibility.canBeSeen else { return .background }
        var sources: Set<MetricSourceID> = []
        var processes = false
        for claim in claims.values {
            sources.formUnion(claim.sources)
            processes = processes || claim.processes
        }
        return Attention(vitals: VitalsAttention(watched: sources), processes: processes)
    }

    /// Whether connections are to be watched now: some claim asks for them, and they can be seen.
    public var wantsConnections: Bool {
        visibility.canBeSeen && claims.values.contains(where: \.connections)
    }

    /// Tells `listener` whether connections are watched, at each change from now on; `nil` tells nobody. It can be set
    /// after pages have claimed, and replaced: a new one is taken to know of nobody looking, and is told at once if
    /// somebody is. The vitals never wait for it.
    public func tellConnections(to listener: (@Sendable (Bool) async -> Void)?) {
        connections.setListener(listener)
    }

    /// Returns once the connections' listener has been told what is wanted now. For tests.
    func settleConnections() async {
        await connections.settle()
    }

    /// Takes what a consumer shows while it can be seen, replacing its last claim.
    public func claim(_ claim: Claim, for consumer: Consumer) {
        let next: Claim? = claim == .none ? nil : claim
        guard claims[consumer] != next else { return }
        claims[consumer] = next
        changed()
    }

    /// Takes a consumer's claim away: it shows nothing now.
    public func withdraw(_ consumer: Consumer) {
        claim(.none, for: consumer)
    }

    /// Takes whether the displays are awake and the session active.
    public func setVisibility(_ visibility: MeterVisibility) {
        guard visibility != self.visibility else { return }
        self.visibility = visibility
        changed()
    }

    /// Whether a set of sources is watched now, as last told, and since when: the latest time one of them was set to
    /// be watched. Not watched when any of them is not, or when the set is empty.
    func watch(of sources: Set<MetricSourceID>) -> MeterWatch {
        let dates = sources.map { since[$0] }
        guard !dates.isEmpty, dates.allSatisfy({ $0 != nil }) else { return .background }
        return MeterWatch(isWatched: true, since: dates.compactMap(\.self).max())
    }

    /// When a source was last set to be watched, or `nil` while it is not watched.
    func watchedSince(_ source: MetricSourceID) -> Date? {
        since[source]
    }

    /// Returns once the providers have been told what is wanted now, telling them if no task is doing so already.
    public func settle() async {
        guard !isApplying else {
            await withCheckedContinuation { waiters.append($0) }
            return
        }
        isApplying = true
        while applied != wanted {
            let attention = wanted
            if applied?.vitals != attention.vitals {
                await provider.setAttention(attention.vitals)
                let time = now()
                for source in attention.vitals.watched where since[source] == nil {
                    since[source] = time
                }
                for source in since.keys where !attention.vitals.watched.contains(source) {
                    since[source] = nil
                }
            }
            if attention.processes != processesApplied {
                await processes?.setWatched(attention.processes)
                processesApplied = attention.processes
            }
            applied = attention
            let count = attention.vitals.watched.count
            Self.log
                .debug(
                    "Sources watched: \(count, privacy: .public), processes: \(attention.processes, privacy: .public)"
                )
        }
        isApplying = false
        let waiting = waiters
        waiters = []
        for waiter in waiting {
            waiter.resume()
        }
    }

    private func changed() {
        connections.want(wantsConnections)
        Task { await self.settle() }
    }
}
