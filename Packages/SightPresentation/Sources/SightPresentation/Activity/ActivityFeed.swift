// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// Feeds the main window's Activity section (B3 at 1×; docs/engineering/views.md §13.5), in demo mode from the sample
/// day, and in live mode, which has no source of connections yet (M2-07), with the Unavailable state alone.
///
/// **When it works.** Only while Activity can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(_:)`, as System
/// follows it: the window open, on screen and not minimized, the app not hidden, Activity selected, the displays awake
/// and the session active): each time it comes into sight, which catches up once on what it missed, at each change of
/// depth while shown, and when asked (`refresh()`, the view's minute tick, which runs only while `isShown`), it reads
/// the source at the clock's moment and publishes the timeline at the depth the section shows. Hidden, it reads and
/// words nothing and keeps what it published; closed (`close()`), it publishes nothing more.
///
/// **Where the words are made.** Grouping and wording run on `ActivityWording`, off the main actor, which also builds
/// each line's drawn text, so the main actor only compares and publishes a timeline. A burst is worded once per depth
/// and kept with its lines until it changes, or, for a line that reads against the time, until the watermark moves
/// (`ActivityWording`); the view takes the lines as they are and cannot word one. Reads run one after another, and a
/// read made stale by a later one publishes nothing. Each read also asks whether the Mac is offline
/// (`ActivityConnectivity`), for F2's Offline banner.
@MainActor
@Observable
public final class ActivityFeed {
    /// What the Activity section shows: `nil` before the first timeline, `.unavailable` with no source.
    public private(set) var page: ActivityPage?

    @ObservationIgnored private let wording: ActivityWording?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var depth: Depth = .glance
    /// Whether Activity can be seen, as the window last said: the view ticks only while it can.
    public private(set) var isShown = false
    /// How many times Activity came into sight. Each time, and only then, the page chooses anew how its days are told
    /// (`ActivityDayForms`), by hour or not.
    @ObservationIgnored private var showings = 0
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// How many bursts were worded, how many timelines were read, and how many were published (differed from the
    /// one shown): for tests and measurement.
    @ObservationIgnored private(set) var burstsWorded = 0
    /// How many events that are not connections were made (views.md §13.12, §13.13): once each, for both depths.
    @ObservationIgnored private(set) var eventsWorded = 0
    @ObservationIgnored private(set) var reads = 0
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - source: Where the inputs are read, or `nil` when this build has none (live mode before M2-07): the section
    ///     then shows the Unavailable state.
    ///   - context: What the sentences are made with. Its reserved names come from the same registry the source named
    ///     its agents by.
    ///   - connectivity: Where the network path's state is read for the Offline banner, or `nil` to read none.
    ///   - now: The source's clock: the demo clock in demo mode.
    public convenience init(
        source: ActivitySource?,
        context: SentenceContext,
        connectivity: ActivityConnectivity? = nil,
        now: @escaping @Sendable () -> Date
    ) {
        self.init(
            wording: source.map { ActivityWording(source: $0, context: context) },
            connectivity: connectivity,
            now: now
        )
    }

    /// A feed with no source of connections (live mode before M2-07): the Unavailable state alone. It takes no sentence
    /// context, so nothing is read, hashed or parsed to make it.
    public static func unavailable() -> ActivityFeed {
        ActivityFeed(wording: nil, connectivity: nil, now: { .now })
    }

    private init(wording: ActivityWording?, connectivity: ActivityConnectivity?, now: @escaping @Sendable () -> Date) {
        self.wording = wording
        self.connectivity = connectivity
        self.now = now
        page = wording == nil ? .unavailable : nil
    }

    /// Whether Activity can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once, so what changed
    /// while it could not be seen shows at once.
    public func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        if shown {
            showings += 1
            read()
        }
    }

    /// The depth Activity shows. The lines are worded again at it while Activity can be seen.
    public func setDepth(_ depth: Depth) {
        guard depth != self.depth else { return }
        self.depth = depth
        if isShown {
            read()
        }
    }

    /// Reads the source again while Activity can be seen: once a minute (`ActivitySectionView`), so the times and the
    /// lines that read against the time move on; only those are worded again (`ActivityWording`). While it cannot be
    /// seen, nothing is read or worded.
    public func refresh() {
        if isShown {
            read()
        }
    }

    /// The window is closing: nothing more is read or published.
    public func close() {
        isClosed = true
        isShown = false
        reading?.cancel()
    }

    /// Returns once every read asked for so far has finished. For tests.
    func settle() async {
        await reading?.value
    }

    private func read() {
        guard let wording, !isClosed else { return }
        latest += 1
        let request = latest
        let (depth, showing) = (depth, showings)
        let moment = now()
        let previous = reading
        let connectivity = connectivity
        reading = Task { [weak self] in
            await previous?.value
            let isOffline = await connectivity?.isOffline(moment) ?? false
            let result = await wording.read(
                through: moment, depth: depth, isOffline: isOffline, showing: showing
            )
            self?.publish(result, request: request)
        }
    }

    private func publish(_ result: ActivityWording.Read, request: Int) {
        burstsWorded += result.worded
        eventsWorded += result.eventsWorded
        reads += 1
        guard request == latest, !isClosed else { return }
        let page = ActivityPage.timeline(result.timeline)
        if page != self.page {
            self.page = page
            published += 1
        }
    }
}
