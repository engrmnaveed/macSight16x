// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// Feeds the menu bar meter from a vitals provider: the sampler, or demo mode's hour.
///
/// It claims the meter's three sources on the attention board, which has them read every second while the meter can
/// be seen, fills the network row's peak from the hour the provider already holds, works the picture out once when it
/// starts and then once per sampler wakeup (`MeterWakeups`), and passes it to the presenter, which touches the status
/// item only when the picture changes. While the meter cannot be seen, the presenter leaves the item alone and the
/// board watches nothing. A reading is judged by when the board last set the meter's sources to be watched. How many
/// agents run comes from elsewhere (`countAgents(by:)`), and no picture waits for it.
///
/// It follows what a person chose for the meter (`follow(_:)`): the rows, and how often it changes. At five seconds it
/// claims nothing, so the sources are read at their slower interval, which is that, unless something else on screen
/// has them read faster; then the meter changes with those reads.
///
/// "Now" is the provider's own: the Mac's clock live, the demo clock in demo mode (`VitalsWiring.now`).
@MainActor
public final class MeterFeed<Display: MeterDisplay> {
    /// What it follows of the settings, taken together.
    private struct Choice: Equatable {
        let rows: [MeterRow]
        let pace: MeterPace
    }

    private let provider: any VitalsProvider
    private let now: @Sendable () -> Date
    private let presenter: MeterPresenter<Display>
    private let board: AttentionBoard
    private var wakeups = MeterWakeups(available: [])
    private var visibility = MeterVisibility()
    private let agents: MeterAgents
    private var pace = MeterPace.everySecond

    /// Whether the meter's claim stands, from `begin()` on: a change of pace before it claims nothing.
    private var hasBegun = false

    private var task: Task<Void, Never>?
    private var following: Following<Choice>?

    /// How many pictures have been worked out, so tests can count them per wakeup.
    private(set) var picturesWorkedOut = 0

    /// The question this picture has out, if any.
    var countingAgents: Task<Void, Never>? {
        agents.question
    }

    /// Makes a feed that reads `provider` at `now`, claims the meter's sources on `board`, and shows what it reads
    /// through `presenter`.
    public init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        presenter: MeterPresenter<Display>,
        board: AttentionBoard
    ) {
        self.provider = provider
        self.now = now
        self.presenter = presenter
        self.board = board
        agents = MeterAgents(now: now)
        agents.onChange = { [weak self] in
            Task { await self?.workOut() }
        }
    }

    /// Lights the meter's last row, and says in its label, how many agents and bots run, as `count` answers; `nil`
    /// counts none and leaves the row unlit, as when the app starts. It can be set and taken away while the meter runs.
    ///
    /// `count` is asked at each picture, and must say that how many run is not known whenever the source of sessions
    /// is not observing: the meter cannot tell that from a number that stays the same. The meter never waits for it.
    public func countAgents(by count: (@Sendable () async -> Observed<RunningAgents>)?) {
        agents.setSource(count)
        // Before the first picture there is nothing to change: it is made once the network's hour is known.
        guard presenter.picture != nil else { return }
        Task { await self.present() }
    }

    /// Starts feeding the meter as a person chose it, until `stop()`.
    public func start(following settings: AppSettings) {
        guard task == nil else { return }
        follow(settings)
        start()
    }

    /// Starts feeding the meter with every row, every second: for a test or a measurement that has no settings.
    func start() {
        guard task == nil else { return }
        task = Task { await self.run() }
    }

    /// Takes the rows and the pace a person chose, now and each time they change.
    func follow(_ settings: AppSettings) {
        following = Following {
            Choice(rows: settings.meter.shown, pace: settings.meterPace)
        } take: { [weak self] choice in
            self?.presenter.setRows(choice.rows)
            self?.setPace(choice.pace)
        }
    }

    /// Takes how often the meter is to change.
    func setPace(_ pace: MeterPace) {
        self.pace = pace
        if hasBegun {
            claim()
        }
    }

    /// Asks for the meter's sources to be read every second, or, at the slower pace, for nothing.
    private func claim() {
        let claim: AttentionBoard.Claim = switch pace {
        case .everySecond: AttentionBoard.Claim(sources: MeterSources.all)
        case .everyFiveSeconds: .none
        }
        board.claim(claim, for: .meter)
    }

    /// Stops feeding the meter. The last picture stays on the item.
    public func stop() {
        task?.cancel()
        task = nil
        following = nil
    }

    /// Takes whether the meter can be seen: the item is left alone while not, and shown at once when it can be again.
    /// What is watched follows the same visibility on the attention board (`AttentionBoard.setVisibility(_:)`).
    public func setVisibility(_ visibility: MeterVisibility) {
        let wasSeen = self.visibility.canBeSeen
        self.visibility = visibility
        presenter.setCanBeSeen(visibility.canBeSeen)
        if visibility.canBeSeen, !wasSeen {
            // The readings may have changed while nobody could see them: show them now, not at the next wakeup.
            Task { await self.present() }
        }
    }

    /// When the meter's sources were last set to be watched, on the provider's clock, or `nil` while they are not.
    var watchedSince: Date? {
        board.watch(of: MeterSources.all).since
    }

    /// Runs until cancelled: starts the meter, then works it out at every wakeup.
    func run() async {
        let updates = await begin()
        for await update in updates {
            guard !Task.isCancelled else { return }
            await take(update)
        }
    }

    /// Claims the meter's sources and waits until the provider has been told, subscribes to the updates, fills the
    /// network peak from the hour and works the first picture out. Returns the updates, so neither a wakeup nor an
    /// erase of the hour is missed after it was read.
    func begin() async -> AsyncStream<VitalsUpdate> {
        hasBegun = true
        claim()
        await board.settle()
        let updates = await provider.updates()
        let hourAgo = now().addingTimeInterval(-3600)
        let received = await provider.points(of: MetricID(NetworkMetrics.receivedRate), since: hourAgo)
        let sent = await provider.points(of: MetricID(NetworkMetrics.sentRate), since: hourAgo)
        presenter.recordNetworkHour(
            received: VitalSeries(readInterval: nil, points: received.map(VitalsMapping.point)),
            sent: VitalSeries(readInterval: nil, points: sent.map(VitalsMapping.point)),
            now: now()
        )
        let capabilities = await provider.capabilities()
        wakeups = MeterWakeups(available: Set(capabilities.filter(\.value.isAvailable).keys))
        await present()
        return updates
    }

    /// Takes one update from the provider, and works the picture out if it completes a wakeup.
    func take(_ update: VitalsUpdate) async {
        if case .historyErased = update {
            hourErased()
        }
        guard wakeups.take(update) else { return }
        await present()
    }

    /// Works the picture out from the provider now and hands it to the presenter, and asks how many agents run for the
    /// next one.
    func present() async {
        await workOut()
        agents.ask()
    }

    /// Works the picture out and hands it to the presenter. The count of agents is the one that stands in the turn the
    /// picture is made, so an older one never replaces a newer.
    private func workOut() async {
        var readings = await MeterReadings.read(from: provider, watch: board.watch(of: MeterSources.all), now: now)
        readings.agents = agents.reading(at: readings.now)
        picturesWorkedOut += 1
        presenter.present(readings)
    }
}

extension MeterFeed: HourHolder {
    /// Takes that the hour was erased, from the sampler and from the wiring that made the feed: a meter that fell far
    /// behind the sampler can lose its message. The network row's peak goes with the hour, and the picture stays until
    /// the next wakeup: a second later, or up to five where the person chose the slower rate.
    func hourErased() {
        presenter.forgetNetworkHour()
    }
}
