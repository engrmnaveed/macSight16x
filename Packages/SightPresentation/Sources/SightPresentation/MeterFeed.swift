// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import SightVitals

/// Feeds the menu bar meter from a vitals provider: the sampler, or demo mode's hour.
///
/// It tells the provider which sources to read every second while the meter can be seen, fills the network row's
/// peak from the hour the provider already holds, works the picture out once when it starts and then once per sampler
/// wakeup (`MeterWakeups`), and passes it to the presenter, which touches the status item only when the picture
/// changes. While the meter cannot be seen, nothing is watched and the presenter leaves the item alone. While Glance is
/// open, the source of its fourth tile is watched too (`setGlanceSources(_:)`): this is the one place the app tells
/// the sampler what is watched.
///
/// "Now" is the provider's own: the Mac's clock live, the demo clock in demo mode (`VitalsWiring.now`).
@MainActor
public final class MeterFeed<Display: MeterDisplay> {
    private static var log: SightLog {
        SightLog(.presentation)
    }

    private let provider: any VitalsProvider
    private let now: @Sendable () -> Date
    private let presenter: MeterPresenter<Display>
    private var wakeups = MeterWakeups(available: [])
    private var visibility = MeterVisibility()

    /// Sources watched for Glance while it is open (`setGlanceSources(_:)`), on top of the meter's.
    private var glanceSources: Set<MetricSourceID> = []

    /// What the provider was last told, and what it is to be told.
    private var appliedAttention: VitalsAttention?
    private var watch = MeterWatch.background
    private var isApplyingAttention = false

    private var task: Task<Void, Never>?

    /// How many pictures have been worked out, so tests can count them per wakeup.
    private(set) var picturesWorkedOut = 0

    /// Makes a feed that reads `provider` at `now` and shows what it reads through `presenter`.
    public init(provider: any VitalsProvider, now: @escaping @Sendable () -> Date, presenter: MeterPresenter<Display>) {
        self.provider = provider
        self.now = now
        self.presenter = presenter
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

    /// Takes whether the meter can be seen: the sampler's attention follows, and the item is left alone while not.
    public func setVisibility(_ visibility: MeterVisibility) {
        let wasSeen = self.visibility.canBeSeen
        self.visibility = visibility
        presenter.setCanBeSeen(visibility.canBeSeen)
        Task { await self.applyAttention() }
        if visibility.canBeSeen, !wasSeen {
            // The readings may have changed while nobody could see them: show them now, not at the next wakeup.
            Task { await self.present() }
        }
    }

    /// Takes the sources Glance shows besides the meter's, watched while it is open and the meter can be seen; an
    /// empty set when it closes. The sampler is told only when they change. The app's one place that tells the
    /// sampler what is watched is here.
    public func setGlanceSources(_ sources: Set<MetricSourceID>) {
        guard sources != glanceSources else { return }
        glanceSources = sources
        Task { await self.applyAttention() }
    }

    /// When the meter's sources were last set to be watched, on the provider's clock, or `nil` while they are not.
    var watchedSince: Date? {
        watch.since
    }

    /// Runs until cancelled: starts the meter, then works it out at every wakeup.
    func run() async {
        let updates = await begin()
        for await update in updates {
            guard !Task.isCancelled else { return }
            await take(update)
        }
    }

    /// Tells the provider what is watched, fills the network peak from the hour, subscribes to the updates and works
    /// the first picture out. Returns the updates, so the wakeups after it are not missed.
    func begin() async -> AsyncStream<VitalsUpdate> {
        await applyAttention()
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
        let readings = await MeterReadings.read(from: provider, watch: watch, now: now)
        picturesWorkedOut += 1
        presenter.present(readings)
    }

    /// Tells the provider the attention the visibility and Glance ask for, one change at a time and the latest last.
    func applyAttention() async {
        guard !isApplyingAttention else { return }
        isApplyingAttention = true
        defer { isApplyingAttention = false }
        while appliedAttention != visibility.attention(alsoWatching: glanceSources) {
            let attention = visibility.attention(alsoWatching: glanceSources)
            await provider.setAttention(attention)
            let isWatched = attention.watched.isSuperset(of: MeterSources.all)
            if isWatched != watch.isWatched {
                watch = MeterWatch(isWatched: isWatched, since: isWatched ? now() : nil)
            }
            appliedAttention = attention
            Self.log.debug("Meter sources watched: \(isWatched, privacy: .public)")
        }
    }
}
