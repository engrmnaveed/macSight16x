// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// Feeds the main window's Agents list (B6, F3; docs/engineering/views.md §14.5), in demo mode from the sample day, and
/// in live mode, where nothing reads sessions yet, with the Unavailable state alone.
///
/// **When it works.** Only while Agents can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(.agents)`): when it
/// comes into sight, which catches up once on what it missed, and when asked while shown (`refresh()`, the view's
/// minute tick). Hidden, it reads and words nothing and keeps the page it had; closed (`close()`), it publishes nothing
/// more.
///
/// **What it publishes.** Reads run one after another, off the main actor (`AgentsWording`), and only the last one
/// asked for is published, and only while the list can still be seen: one made stale by a later one, by the list being
/// hidden or by the window closing publishes nothing, whatever its source gives back and whenever. One still waiting
/// its turn when that happens is never started. A page equal to the one shown is not published again.
///
/// The list reads the same at every depth (the lead's ruling Q18 on M2-12), so the feed has none.
@MainActor
@Observable
public final class AgentsFeed {
    /// What the Agents section shows: `nil` before the first page, `.unavailable` with no source.
    public private(set) var page: AgentsPage?

    /// Whether Agents can be seen, as the window last said: the view ticks only while it can.
    public private(set) var isShown = false

    @ObservationIgnored private let wording: AgentsWording?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var sessions: [AgentRow.Identity: SessionID] = [:]
    @ObservationIgnored private var isClosed = false
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var reading: Task<Void, Never>?

    /// How many reads were started, how many finished, and how many pages were published: for tests and measurement.
    @ObservationIgnored private(set) var started = 0
    @ObservationIgnored private(set) var finished = 0
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - source: Where the list is read, or `nil` when this build has none: the section then shows the Unavailable
    ///     state.
    ///   - context: What the sentences are made with. Its reserved names come from the same registry the source named
    ///     its agents by.
    ///   - connectivity: Where the network path's state is read for the Offline banner, or `nil` to read none.
    ///   - now: The source's clock: the demo clock in demo mode.
    public convenience init(
        source: AgentsSource?,
        context: SentenceContext,
        connectivity: ActivityConnectivity? = nil,
        now: @escaping @Sendable () -> Date
    ) {
        self.init(
            wording: source.map { AgentsWording(source: $0, context: context) },
            connectivity: connectivity,
            now: now
        )
    }

    /// A feed with no source of sessions: "Agents aren't visible yet." alone. It takes no sentence context, so nothing
    /// is read, hashed or parsed to make it.
    public static func unavailable() -> AgentsFeed {
        AgentsFeed(wording: nil, connectivity: nil, now: { .now })
    }

    private init(wording: AgentsWording?, connectivity: ActivityConnectivity?, now: @escaping @Sendable () -> Date) {
        self.wording = wording
        self.connectivity = connectivity
        self.now = now
        page = wording == nil ? .unavailable(AgentsUnavailable(.notVisibleYet)) : nil
    }

    /// Whether Agents can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once; going out of it drops
    /// whatever is being read.
    public func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        if shown {
            read()
        } else {
            drop()
        }
    }

    /// Reads the source again while Agents can be seen: once a minute, so that the lengths of time move on.
    public func refresh() {
        if isShown {
            read()
        }
    }

    /// The window is closing: nothing more is read or published.
    public func close() {
        isClosed = true
        isShown = false
        drop()
    }

    /// The session behind a row of the page shown, for a click on it, or `nil` for a row that has none (a possible
    /// agent's) or that is not on the page.
    public func session(of row: AgentRow.Identity) -> SessionID? {
        sessions[row]
    }

    /// Returns once every read asked for so far has finished or been dropped. For tests.
    func settle() async {
        await reading?.value
    }

    /// Makes whatever is being read stale and tells its source to stop.
    private func drop() {
        latest += 1
        reading?.cancel()
    }

    private func read() {
        guard let wording, !isClosed else { return }
        latest += 1
        let request = latest
        let moment = now()
        let previous = reading
        let connectivity = connectivity
        reading = Task { [weak self] in
            await previous?.value
            guard self?.latest == request else { return }
            let isOffline = await connectivity?.isOffline(moment) ?? false
            guard self?.begin(request) == true else { return }
            let result = await wording.read(at: moment, isOffline: isOffline)
            self?.publish(result, request: request)
        }
    }

    /// Whether a read is still the last one asked for, and so is started.
    private func begin(_ request: Int) -> Bool {
        guard request == latest else { return false }
        started += 1
        return true
    }

    private func publish(_ result: AgentsWording.Read, request: Int) {
        finished += 1
        guard request == latest else { return }
        sessions = result.sessions
        if result.page != page {
            page = result.page
            published += 1
        }
    }
}
