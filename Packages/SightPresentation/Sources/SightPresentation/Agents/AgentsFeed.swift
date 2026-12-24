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
/// **What it publishes.** Each read runs off the main actor (`AgentsWording`) and waits for no other. Asking for one
/// tells the read that is out to stop, as hiding and closing do, and only the last one asked for is published, and only
/// while the list can still be seen: whatever a dropped one gives back, and whenever, changes nothing. One dropped
/// before its source was asked never asks it. A page equal to the one shown is not published again.
///
/// **What no source can do** is hold up the page. A read has `readLimit` to answer in. After that it is told to stop
/// and dropped, and the page says that it could not be read, until the next read: a minute later, or when the list is
/// shown again, which begins with no page.
///
/// The list reads the same at every depth (the lead's ruling Q18 on M2-12), so the feed has none.
@MainActor
@Observable
public final class AgentsFeed {
    /// How long a read may take, the network path's state and the source together, before the page says that it could
    /// not be read. It is well under the minute between two reads, so the next read never cuts off a slow one.
    public nonisolated static let readLimit = Duration.seconds(10)

    /// What the Agents section shows: `nil` before the first page, `.unavailable` with no source and after a read that
    /// did not answer.
    public private(set) var page: AgentsPage?

    /// Whether Agents can be seen, as the window last said.
    public private(set) var isShown = false

    /// Whether the view asks for a newer page once a minute (`refresh()`): while Agents can be seen, and never with no
    /// source, whose one page no read can change.
    public var isRefreshing: Bool {
        isShown && wording != nil
    }

    @ObservationIgnored private let wording: AgentsWording?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let waitForLimit: @Sendable () async -> Void
    @ObservationIgnored private var isClosed = false

    /// Of the read published last: the session behind each row, the number of everything listed, and how many sessions
    /// were left out.
    @ObservationIgnored private var sessions: [AgentRow.Identity: SessionID] = [:]
    @ObservationIgnored private var identities = AgentsIdentities()
    @ObservationIgnored private var refused = 0

    /// The number of the last read asked for, or a later one once it was dropped: a read with another is stale.
    @ObservationIgnored private var latest = 0
    /// The last read asked for, and the wait for its limit.
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    /// Whether the page is the one that says a read did not answer.
    @ObservationIgnored private var hasGivenUp = false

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
            source: source,
            context: context,
            connectivity: connectivity,
            now: now,
            waitForLimit: Self.waitForReadLimit
        )
    }

    /// The same, with what the wait for a read's limit is: a test passes one it ends itself. It returns once the limit
    /// has passed, or when its task is cancelled.
    convenience init(
        source: AgentsSource?,
        context: SentenceContext,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void
    ) {
        self.init(
            wording: source.map { AgentsWording(source: $0, context: context) },
            connectivity: connectivity,
            now: now,
            waitForLimit: waitForLimit
        )
    }

    /// A feed with no source of sessions: "Agents aren't visible yet." alone. It takes no sentence context, so nothing
    /// is read, hashed or parsed to make it.
    public static func unavailable() -> AgentsFeed {
        AgentsFeed(wording: nil, connectivity: nil, now: { .now }, waitForLimit: waitForReadLimit)
    }

    private init(
        wording: AgentsWording?,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void
    ) {
        self.wording = wording
        self.connectivity = connectivity
        self.now = now
        self.waitForLimit = waitForLimit
        page = wording == nil ? .unavailable(AgentsUnavailable(.notVisibleYet)) : nil
    }

    /// Waits as long as a read may take, on a clock that stands still while the Mac sleeps. Glance's agents, which read
    /// the same source, wait as long (`GlanceActorsFeed`).
    nonisolated static func waitForReadLimit() async {
        try? await Task.sleep(for: readLimit, tolerance: .seconds(1), clock: .suspending)
    }

    /// Whether Agents can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once, from no page when the
    /// last read did not answer; going out of it drops whatever is being read.
    public func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        guard shown else {
            drop()
            return
        }
        if hasGivenUp, !isClosed {
            hasGivenUp = false
            page = nil
        }
        read()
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

    /// Returns once the last read asked for has finished or been dropped, which one whose source never answers never
    /// does. For tests.
    func settle() async {
        await reading?.value
    }

    /// Returns once the limit of the last read asked for has passed and been acted on, or was called off. For tests.
    func settleLimit() async {
        await limit?.value
    }
}

// MARK: - Reads

private extension AgentsFeed {
    nonisolated static var log: SightLog {
        SightLog(.presentation)
    }

    /// Makes whatever is being read stale and tells its source to stop. It never waits for it.
    func drop() {
        latest += 1
        reading?.cancel()
        limit?.cancel()
    }

    func read() {
        guard let wording, !isClosed else { return }
        drop()
        let request = latest
        let moment = now()
        let (connectivity, identities, waitForLimit) = (connectivity, identities, waitForLimit)
        reading = Task { [weak self] in
            let isOffline = await connectivity?.isOffline(moment) ?? false
            guard self?.begin(request) == true else { return }
            let result = await wording.read(at: moment, isOffline: isOffline, identities: identities)
            self?.finish(result, request: request)
        }
        limit = Task { [weak self] in
            await waitForLimit()
            guard !Task.isCancelled else { return }
            self?.giveUp(request)
        }
    }

    /// Whether a read is still the last one asked for, and so is started.
    func begin(_ request: Int) -> Bool {
        guard request == latest else { return false }
        started += 1
        return true
    }

    /// Publishes a read that is still the last one asked for, and keeps of it what the next one goes on from.
    func finish(_ result: AgentsWording.Read, request: Int) {
        finished += 1
        guard request == latest else { return }
        limit?.cancel()
        sessions = result.sessions
        identities = result.identities
        note(refused: result.refused)
        hasGivenUp = false
        publish(result.page)
    }

    /// Drops a read that is still out when its limit has passed, and says on the page that it could not be read. The
    /// numbers of the rows shown before are kept, so that they are the same rows once a read answers again.
    func giveUp(_ request: Int) {
        guard request == latest else { return }
        drop()
        Self.log.error("Agents list: a read did not answer in time and was dropped")
        sessions = [:]
        hasGivenUp = true
        publish(.unavailable(.notRead))
    }

    func publish(_ new: AgentsPage) {
        if new != page {
            page = new
            published += 1
        }
    }

    /// Logs how many sessions were left out because their parts cannot be right, when that changes.
    func note(refused count: Int) {
        guard count != refused else { return }
        refused = count
        Self.log.error("Agents list: \(count, privacy: .public) sessions left out, their parts cannot be right")
    }
}
