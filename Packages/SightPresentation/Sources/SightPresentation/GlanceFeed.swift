// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// Feeds Glance from a vitals provider while it is open (docs/engineering/views.md §6.4).
///
/// Opening builds the first model at once and then one a second until Glance closes; closed, it builds nothing and
/// holds no model. The model's tiles come from the provider (`GlanceReadings`), its header from `GlanceStatusText`
/// and the menu bar's own picture, and its "now" from the provider's clock: the Mac's live, the demo clock in demo
/// mode. A model equal to the one shown is not assigned again, so the view is not told.
///
/// While open it asks for the fourth tile's source to be watched (the battery, or disk space on a Mac without one),
/// through `watch`, which the app points at Glance's claim on the attention board (`AttentionBoard`); on closing, for
/// nothing.
@MainActor
@Observable
public final class GlanceFeed {
    private static var log: SightLog {
        SightLog(.presentation)
    }

    /// What Glance shows, or `nil` while it is closed and before the first model.
    public private(set) var model: GlanceVitalsModel?

    /// Whether Glance is open.
    public private(set) var isOpen = false

    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let meter: @MainActor () -> MeterPicture?
    @ObservationIgnored private let watch: @MainActor (Set<MetricSourceID>) -> Void
    @ObservationIgnored private let refreshInterval: Duration
    @ObservationIgnored private var openedAt: Date?
    @ObservationIgnored private var watched: Set<MetricSourceID> = []
    @ObservationIgnored private var task: Task<Void, Never>?

    /// How many models were built, and how many differed from the one before: for tests and measurement.
    @ObservationIgnored private(set) var modelsBuilt = 0
    @ObservationIgnored private(set) var modelChanges = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - provider: Where vitals are read from.
    ///   - now: The provider's clock.
    ///   - meter: The menu bar meter's picture, for the header (`MeterPresenter.picture`); `nil` draws it unlit.
    ///   - watch: Asks for sources to be watched besides the meter's.
    ///   - refreshInterval: How often the model is built while Glance is open.
    public init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        meter: @escaping @MainActor () -> MeterPicture?,
        watch: @escaping @MainActor (Set<MetricSourceID>) -> Void,
        refreshInterval: Duration = .seconds(1)
    ) {
        self.provider = provider
        self.now = now
        self.meter = meter
        self.watch = watch
        self.refreshInterval = refreshInterval
    }

    /// Opens: builds the first model, then one every `refreshInterval` until `close()`. Returns once the first model
    /// is built, so the panel can show with it.
    public func open() async {
        guard !isOpen else { return }
        isOpen = true
        openedAt = now()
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

    /// Closes: stops building, lets go of the model, and stops watching the fourth tile's source.
    public func close() {
        guard isOpen else { return }
        isOpen = false
        task?.cancel()
        task = nil
        openedAt = nil
        model = nil
        setWatched([])
    }

    /// Builds the model from the provider now, while open.
    func refresh() async {
        guard isOpen, let openedAt else { return }
        let readings = await GlanceReadings.read(from: provider, now: now, openedAt: openedAt)
        // Closed, or closed and opened again, while it read: this model is not the one to show.
        guard isOpen, self.openedAt == openedAt else { return }
        setWatched([readings.fourthSource])
        let next = GlanceVitalsModel(
            status: GlanceStatus(
                sentence: GlanceStatusText.sentence,
                detail: GlanceStatusText.detail(connectivity: readings.connectivity)
            ),
            meter: meter() ?? MeterPicture(cpu: 0, memory: 0, network: 0, agents: 0),
            tiles: readings.tiles,
            now: readings.now
        )
        modelsBuilt += 1
        guard next != model else { return }
        model = next
        modelChanges += 1
    }

    private func setWatched(_ sources: Set<MetricSourceID>) {
        guard sources != watched else { return }
        watched = sources
        watch(sources)
        Self.log.debug("Glance sources watched: \(sources.count, privacy: .public)")
    }
}
