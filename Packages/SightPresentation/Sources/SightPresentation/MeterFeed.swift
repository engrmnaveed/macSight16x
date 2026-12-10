// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// Feeds the menu bar meter from a vitals provider: the sampler, or demo mode's hour.
///
/// It claims the meter's three sources on the attention board, which has them read every second while the meter can
/// be seen, fills the network row's peak from the hour the provider already holds, works the picture out once when it
/// starts and then once per sampler wakeup (`MeterWakeups`), and passes it to the presenter, which touches the status
/// item only when the picture changes. While the meter cannot be seen, the presenter leaves the item alone and the
/// board watches nothing. A reading is judged by when the board last set the meter's sources to be watched.
///
/// "Now" is the provider's own: the Mac's clock live, the demo clock in demo mode (`VitalsWiring.now`).
@MainActor
public final class MeterFeed<Display: MeterDisplay> {
    private let provider: any VitalsProvider
    private let now: @Sendable () -> Date
    private let presenter: MeterPresenter<Display>
    private let board: AttentionBoard
    private var wakeups = MeterWakeups(available: [])
    private var visibility = MeterVisibility()

    private var task: Task<Void, Never>?

    /// How many pictures have been worked out, so tests can count them per wakeup.
    private(set) var picturesWorkedOut = 0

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
    }

    /// Starts feeding the meter, until `stop()`.
    public func start() {
        guard task == nil else { return }
        task = Task { await self.run() }
    }

    /// Stops feeding the meter. The last picture stays on the item.
    public func stop() {
        task?.cancel()
        task = nil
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

    /// Claims the meter's sources and waits until the provider has been told, fills the network peak from the hour,
    /// subscribes to the updates and works the first picture out. Returns the updates, so the wakeups after it are not
    /// missed.
    func begin() async -> AsyncStream<VitalsUpdate> {
        board.claim(AttentionBoard.Claim(sources: MeterSources.all), for: .meter)
        await board.settle()
        let hourAgo = now().addingTimeInterval(-3600)
        let received = await provider.points(of: MetricID(NetworkMetrics.receivedRate), since: hourAgo)
        let sent = await provider.points(of: MetricID(NetworkMetrics.sentRate), since: hourAgo)
        presenter.recordNetworkHour(
            received: VitalSeries(readInterval: nil, points: received.map(VitalsMapping.point)),
            sent: VitalSeries(readInterval: nil, points: sent.map(VitalsMapping.point)),
            now: now()
        )
        let updates = await provider.updates()
        let capabilities = await provider.capabilities()
        wakeups = MeterWakeups(available: Set(capabilities.filter(\.value.isAvailable).keys))
        await present()
        return updates
    }

    /// Takes one update from the provider, and works the picture out if it completes a wakeup.
    func take(_ update: VitalsUpdate) async {
        guard wakeups.take(update) else { return }
        await present()
    }

    /// Works the picture out from the provider now and hands it to the presenter.
    func present() async {
        let readings = await MeterReadings.read(from: provider, watch: board.watch(of: MeterSources.all), now: now)
        picturesWorkedOut += 1
        presenter.present(readings)
    }
}
