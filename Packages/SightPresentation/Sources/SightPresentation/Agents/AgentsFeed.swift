// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// Feeds the main window's Agents list (B6, F3; docs/engineering/views.md §14.5) from a source of who runs, demo mode's
/// sample day or the stored day and the session engine, and with none with the Unavailable state alone.
///
/// **When it works.** Only while Agents can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(.agents)`): when it
/// comes into sight, which catches up once on what it missed, and then by one clock (`DayRefresh`), the view's minute
/// tick (`refresh()`) or being told of new data (`dayHasNewData()`); and soon again while Sight is still finding out
/// who runs (`DaySoonAgain`). Hidden, it reads and words nothing and keeps the page it had; closed (`close()`), it
/// publishes nothing more.
///
/// **What it publishes.** Each read runs off the main actor (`AgentsWording`) and waits for no other. Asking for one
/// tells the read that is out to stop, as hiding and closing do, and only the last one asked for is published, and only
/// while the list can still be seen (`DayReads`): whatever a dropped one gives back, and whenever, changes nothing. One
/// dropped before its source was asked never asks it. A page equal to the one shown is not published again.
///
/// **What no source can do** is hold up the page. A read has `readLimit` to answer in. After that it is told to stop
/// and dropped, and the page says that it could not be read, until the next read: a minute later, or when the list is
/// shown again, which begins with no page. So it does where the source says that it could not read.
///
/// **When the day begins again** (`dayBeganAgain()`), at an erase and at midnight, the page goes at once, whether the
/// list can be seen or not, and nothing asked for before then is ever shown. A read finds out by itself that the date
/// is another than at the last one.
///
/// The list reads the same at every depth (the lead's ruling Q18 on M2-12), so the feed has none.
@MainActor
@Observable
public final class AgentsFeed {
    /// How long a read may take, the network path's state and the source together, before the page says that it could
    /// not be read. It is well under the minute between two reads, so the next read never cuts off a slow one.
    public nonisolated static let readLimit = DayReads.partLimit

    /// What the Agents section shows: `nil` before the first page, `.unavailable` with no source and after a read that
    /// did not answer.
    public private(set) var page: AgentsPage?
    private(set) var visit: SessionVisit?
    @ObservationIgnored private var recording: RecordingNotice?

    public func recordingChanged(_ notice: RecordingNotice?) {
        guard !isClosed, recording != notice else { return }
        recording = notice
        if let visit, notice?.keepsRuns != false {
            visit.clear()
            publish(nil)
            refresh()
            return
        }
        guard source != nil else {
            publish(notice == nil ? .unavailable(AgentsUnavailable(.notVisibleYet)) : nil)
            return
        }
        dayBeganAgain()
    }

    /// Whether Agents can be seen, as the window last said.
    public private(set) var isShown = false

    /// Whether the view asks for a newer page once a minute (`refresh()`): while Agents can be seen, where that is what
    /// makes it read, and never with no source, whose one page no read can change.
    public var isRefreshing: Bool {
        isShown && (visit != nil || source?.refresh == .everyMinute)
    }

    /// What a feed reads: the words of its source, which of its reads counts, and what makes it read again.
    private struct Source {
        let wording: AgentsWording
        let reads: DayReads
        let sessionReads: DayReads
        let soon: DaySoonAgain
        let refresh: DayRefresh
    }

    @ObservationIgnored private var source: Source?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var isClosed = false

    /// Of the read published last: the session behind each row, the number of everything listed, and how many sessions
    /// were left out.
    @ObservationIgnored private var sessions: [AgentRow.Identity: SessionID] = [:]
    @ObservationIgnored private var identities = AgentsIdentities()
    @ObservationIgnored private var refused = 0

    /// Whether the page is the one that says that it could not be read.
    @ObservationIgnored private var hasGivenUp = false

    /// How many pages were published: for tests and measurement.
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - source: Where the list is read, or `nil` when this build has none: the section then shows the Unavailable
    ///     state.
    ///   - context: What the sentences are made with. Its reserved names come from the same registry the source named
    ///     its agents by.
    ///   - refresh: What makes it read again while Agents can be seen. It has no default: with it left out, a source
    ///     that tells of new data would be read by two clocks.
    ///   - connectivity: Where the network path's state is read for the Offline banner, or `nil` to read none.
    ///   - now: The source's clock: the demo clock in demo mode.
    public convenience init(
        source: AgentsSource?,
        context: SentenceContext,
        refresh: DayRefresh,
        connectivity: ActivityConnectivity? = nil,
        now: @escaping @Sendable () -> Date
    ) {
        self.init(
            source: source, context: context, refresh: refresh, connectivity: connectivity, now: now, waits: Waits()
        )
    }

    /// What it waits for. A test passes waits that it ends itself.
    struct Waits {
        /// Returns once the limit of a read has passed, or when its task is cancelled.
        var limit: @Sendable () async -> Void = AgentsFeed.waitForReadLimit
        var session: @Sendable () async -> Void = { try? await Task.sleep(for: AgentsFeed.readLimit) }
        /// Returns once so much time has passed, or when its task is cancelled.
        var soon: @Sendable (Duration) async -> Void = DaySoonAgain.wait(for:)
    }

    /// The same, with what the waits are.
    convenience init(
        source: AgentsSource?,
        context: SentenceContext,
        refresh: DayRefresh,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waits: Waits
    ) {
        self.init(
            source: source.map { source in
                Source(
                    wording: AgentsWording(source: source, context: context),
                    reads: DayReads(calendar: context.formatter.calendar, waitForLimit: waits.limit),
                    sessionReads: DayReads(calendar: context.formatter.calendar, waitForLimit: waits.session),
                    soon: DaySoonAgain(wait: waits.soon),
                    refresh: refresh
                )
            },
            connectivity: connectivity,
            now: now
        )
    }

    /// A feed with no source of sessions: "Agents aren't visible yet." alone. It takes no sentence context, so nothing
    /// is read, hashed or parsed to make it.
    public static func unavailable() -> AgentsFeed {
        AgentsFeed(source: nil, connectivity: nil, now: { .now })
    }

    private init(source: Source?, connectivity: ActivityConnectivity?, now: @escaping @Sendable () -> Date) {
        self.source = source
        self.connectivity = connectivity
        self.now = now
        page = source == nil ? .unavailable(AgentsUnavailable(.notVisibleYet)) : nil
    }

    /// Waits as long as a read may take, on a clock that stands still while the Mac sleeps. Glance's agents, which read
    /// the same source, wait as long (`GlanceActorsFeed`).
    nonisolated static func waitForReadLimit() async {
        await DayReads.waitForPartLimit()
    }
}

// MARK: - What the window and the source's side tell it

public extension AgentsFeed {
    /// Whether Agents can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once, from no page when the
    /// last read did not answer or was of another day; going out of it drops whatever is being read.
    func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        guard shown else {
            stop()
            return
        }
        if hasGivenUp, !isClosed {
            hasGivenUp = false
            page = nil
        }
        read()
    }

    /// Reads the source again while Agents can be seen: once a minute, so that the lengths of time move on.
    func refresh() {
        if isShown {
            read()
        }
    }

    /// The day has new data: it is read at once while Agents can be seen, and not at all otherwise, since coming into
    /// sight reads. It may be called as often as there is new data. A read that is out is let finish, and one more
    /// follows it.
    func dayHasNewData() {
        if visit != nil {
            return
        }
        if isShown, source?.reads.hasNewData() == true {
            read()
        }
    }

    /// The day began again: the person's erase of the activity is done, or it is midnight. The page goes at once,
    /// whether Agents can be seen or not, so that no total from before is shown. While Agents can be seen it is read
    /// again. Made while an erase is still to come, the call would read again what is about to go.
    func dayBeganAgain() {
        guard !isClosed else { return }
        beginAgain()
        refresh()
    }

    /// The window is closing: nothing more is read or published.
    func close() {
        isClosed = true
        isShown = false
        leaveSession()
        stop()
    }

    func stopDay() {
        close()
        recording = nil
        beginAgain()
        source = nil
    }

    /// The session behind a row of the page shown, for a click on it, or `nil` for a row that has none (a possible
    /// agent's) or that is not on the page.
    func session(of row: AgentRow.Identity) -> SessionID? {
        sessions[row]
    }

    func section(in window: MainWindowState) -> AgentsSectionView {
        var actions = AgentsActions()
        if source?.wording.source.session != nil {
            actions.open = { [weak self] in self?.open($0, in: window) }
        }
        return AgentsSectionView(
            page: visit?.unavailable ?? page, session: visit?.page, actions: actions,
            onRefresh: isRefreshing ? { @MainActor [weak self] in self?.refresh() } : nil
        )
    }

    func open(_ row: AgentRow.Identity, in window: MainWindowState) {
        guard isShown, !isClosed, window.section == .agents, let source, let id = sessions[row],
              let read = source.wording.source.session else { return }
        leaveSession()
        stop()
        let visit = SessionVisit(row, id, window: window, reads: source.sessionReads, read: read)
        self.visit = visit
        window.showAgentSession(id) { [weak self, weak visit] in
            guard let self, let visit, self.visit === visit else { return }
            self.visit = nil
            visit.clear()
            refresh()
        }
        refresh()
    }
}

// MARK: - For tests and measurement

extension AgentsFeed {
    /// How many reads were started, and how many finished.
    var started: Int {
        source?.reads.started ?? 0
    }

    var finished: Int {
        source?.reads.finished ?? 0
    }

    /// Returns once the last read asked for has finished or been dropped, which one whose source never answers never
    /// does.
    func settle() async {
        await source?.reads.reading?.value
    }

    /// Returns once the limit of the last read asked for has passed and been acted on, or was called off.
    func settleLimit() async {
        await source?.reads.limit?.value
    }

    /// The wait for a read that is soon again, or `nil` with none.
    var waitingForSoon: Task<Void, Never>? {
        source?.soon.waiting
    }
}

// MARK: - Reads

private extension AgentsFeed {
    nonisolated static var log: SightLog {
        SightLog(.presentation)
    }

    /// Makes whatever is being read stale and tells its source to stop. It never waits for it.
    func stop() {
        source?.reads.drop()
        source?.sessionReads.drop()
        source?.soon.stop()
    }

    func leaveSession() {
        let old = visit
        visit = nil
        old?.leave()
    }

    /// Goes over to another day: nothing asked for before is shown, and the page loads. The numbers of the rows go on,
    /// so none is given twice.
    func beginAgain() {
        guard let source else { return }
        leaveSession()
        source.reads.beginAgain()
        source.soon.stop()
        hasGivenUp = false
        sessions = [:]
        identities.endRead()
        publish(nil)
    }

    func read() {
        guard let source, !isClosed, recording?.keepsRuns != false else { return }
        let recording = recording
        let moment = now()
        if source.reads.isAnotherDate(moment) {
            beginAgain()
        }
        if let visit {
            visit.ask(now: now, recording: recording, context: source.wording.context)
            return
        }
        let (wording, reads, connectivity, identities) = (source.wording, source.reads, connectivity, identities)
        reads.ask(at: moment) { [weak self] request in
            let isOffline = await connectivity?.isOffline(moment) ?? false
            guard self != nil, reads.begin(request) else { return }
            let result = await wording.read(
                at: moment, isOffline: isOffline, identities: identities, recording: recording
            )
            self?.finish(result, request: request)
        } isLate: { [weak self] request in
            self?.giveUp(request, "Agents list: a read did not answer in time and was dropped")
        }
    }

    /// Publishes a read that is still the last one asked for, and keeps of it what the next one goes on from.
    func finish(_ result: AgentsWording.Read?, request: Int) {
        guard let source, source.reads.finish(request) else { return }
        guard let result else {
            giveUp(request, "Agents list: the source could not read who runs")
            return
        }
        sessions = result.sessions
        identities = result.identities
        note(refused: result.refused)
        hasGivenUp = false
        publish(result.page)
        source.soon.shown(mayChangeSoon: result.mayChangeSoon) { [weak self] in self?.dayHasNewData() }
        if source.reads.takeNewer() {
            read()
        }
    }

    /// Drops a read, and says on the page that it could not be read. The numbers of the rows shown before are kept, so
    /// that they are the same rows once a read answers again.
    func giveUp(_ request: Int, _ why: StaticString) {
        guard let source, source.reads.giveUp(request) else { return }
        source.soon.stop()
        Self.log.error("\(why, privacy: .public)")
        sessions = [:]
        hasGivenUp = true
        publish(.unavailable(.notRead))
    }

    func publish(_ new: AgentsPage?) {
        let fallback = recording.map { AgentsPage.unavailable(AgentsUnavailable(title: $0.title, detail: $0.detail)) }
        let new = hasGivenUp ? fallback ?? new : new ?? fallback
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
