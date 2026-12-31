// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// Feeds the main window's Network section (B9, F4; docs/engineering/views.md §15.4) from a source of the day, demo
/// mode's sample day or the store's, and with none with the Unavailable state alone. Each read also asks whether the
/// Mac is offline (`ActivityConnectivity`), for F4's banner.
///
/// **When it works.** Only while Network can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(.network)`): when
/// it comes into sight, which catches up once on what it missed, and then by one clock (`DayRefresh`), the view's
/// minute tick (`refresh()`) or being told of new data (`dayHasNewData()`). Hidden, it reads and words nothing, and
/// keeps the page and the ledger it had; closed (`close()`), it publishes nothing more.
///
/// **What it publishes.** Each read runs off the main actor (`LedgerKeeper`) and waits for no other. Asking for one
/// tells the read that is out to stop, as hiding and closing do, and only the last one asked for is published, and only
/// while the list can still be seen (`DayReads`). A page equal to the one shown is not published again.
///
/// **What no source can do** is hold up the page. It has `partLimit` for each part of a day. After that it is told to
/// stop and dropped, and the page says that the day could not be read, until the next read: a minute later, or when
/// the list is shown again, which begins with no page. A day that comes in parts goes on from the last part it was
/// given, so nothing of it is read twice.
///
/// **"Show all"** is the feed's and not the view's, since only the rows that show are worded. Chosen (`showAll()`), the
/// page is made again from the ledger held, at once and with nothing asked of the source, also while a read is out.
/// The list stays open through every read, and while the window is hidden, until another section is chosen (`fold()`)
/// or the window closes. A page made for the other choice, or before the one shown, is never published.
///
/// **When the day begins again** (`dayBeganAgain()`), at an erase and at midnight, the page and the ledger go at once,
/// whether the list can be seen or not, and nothing asked for before then is ever shown. A read finds out by itself
/// that the date is another than at the last one, so a list that comes into sight the next morning, or in a time zone
/// where it is another date, begins with no page.
///
/// The section reads at 1× alone, so the feed has no depth.
@MainActor
@Observable
public final class NetworkFeed {
    /// How long a source may take over each part of a day before the page says that it could not be read. It is well
    /// under the minute between two reads, so the next read never cuts off a slow one that came in one part.
    public nonisolated static let partLimit = DayReads.partLimit

    /// What the Network section shows: `nil` before the first page, `.unavailable` with no source, while the source has
    /// no past connections to give and after a read that did not answer, and else the day (`NetworkPage`).
    private var shown: NetworkPage?
    @ObservationIgnored private var masked: Set<SessionID> = []
    public var page: NetworkPage? {
        if case .list = shown, let source, !source.keeper.source.browsers.ids.isSubset(of: masked) {
            return nil
        }
        return shown
    }

    @ObservationIgnored private var recording: RecordingNotice?

    public func recordingChanged(_ notice: RecordingNotice?) {
        guard !isClosed, recording != notice else { return }
        recording = notice
        guard source != nil else {
            publish(notice == nil ? .unavailable(NetworkUnavailable(.notVisibleYet)) : nil)
            return
        }
        dayBeganAgain()
    }

    /// Which card the day will have, for what stands in its place while there is no page, or `nil` where the source has
    /// not said what it can know.
    public let loading: NetworkCardKind?

    /// Whether Network can be seen, as the window last said.
    public private(set) var isShown = false

    /// Whether the view asks for a newer page once a minute (`refresh()`): while Network can be seen, where that is
    /// what makes it read, and never with no source, whose one page no read can change.
    public var isRefreshing: Bool {
        isShown && source?.refresh == .everyMinute
    }

    /// A feed's day: what keeps it, which of its reads counts, and what makes it read again.
    private struct Source {
        let keeper: LedgerKeeper
        let reads: DayReads
        let refresh: DayRefresh
    }

    /// The day, or `nil` with no source.
    @ObservationIgnored private var source: Source?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var isClosed = false
    /// The keeper being told that the day began again. Tests wait for it.
    @ObservationIgnored private(set) var beginning: Task<Void, Never>?

    /// Whether "Show all" was chosen.
    @ObservationIgnored private var isOpen = false
    /// The number of the last page of the keeper's that was shown.
    @ObservationIgnored private var lastShown: UInt64 = 0
    /// The last page asked for from the ledger held. Tests wait for it.
    @ObservationIgnored private(set) var remaking: Task<Void, Never>?
    /// Whether the page is the one that says the day could not be read.
    @ObservationIgnored private var hasGivenUp = false
    /// How many pages were published: for tests and measurement.
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - source: Where the day is read, or `nil` when this build has no source: the section then shows the
    ///     Unavailable state.
    ///   - running: Who runs now, the same as the Agents list's, for the mark of the apps with an agent inside. With
    ///     `nil`, as in demo mode, only an app with an agent of its own has it. It has no default: with it left out, a
    ///     live page would miss the apps that agents run in, and nothing would say so.
    ///   - context: What the words are made with.
    ///   - refresh: What makes it read again while Network can be seen. It has no default: with it left out, a source
    ///     that tells of new data would be read by two clocks.
    ///   - connectivity: Where the network path's state is read for the Offline banner, or `nil` to read none.
    ///   - now: The source's clock: the demo clock in demo mode.
    public convenience init(
        source: DaySource?,
        running: RunningSessions?,
        context: SentenceContext,
        refresh: DayRefresh,
        connectivity: ActivityConnectivity? = nil,
        now: @escaping @Sendable () -> Date
    ) {
        var agentsInside: LedgerKeeper.AsksAgentsInside?
        if let running {
            agentsInside = { await running.agentsInside(in: $0) }
        }
        self.init(
            source: source,
            agentsInside: agentsInside,
            context: context,
            refresh: refresh,
            connectivity: connectivity,
            now: now,
            waitForLimit: DayReads.waitForPartLimit
        )
    }

    /// The same, with what the wait for a part's limit is: a test passes one it ends itself. It returns once the limit
    /// has passed, or when its task is cancelled.
    convenience init(
        source: DaySource?,
        agentsInside: LedgerKeeper.AsksAgentsInside?,
        context: SentenceContext,
        refresh: DayRefresh,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void
    ) {
        self.init(
            source: source.map { source in
                Source(
                    keeper: LedgerKeeper(source: source, agentsInside: agentsInside, context: context),
                    reads: DayReads(calendar: context.formatter.calendar, waitForLimit: waitForLimit),
                    refresh: refresh
                )
            },
            loading: source?.coverage.canKnowNames.map { $0 ? .byPlace : .byProgram },
            connectivity: connectivity,
            now: now
        )
    }

    /// A feed with no source of connections: "Connections aren't visible yet." alone. It takes no sentence context, so
    /// nothing is read, hashed or parsed to make it.
    public static func unavailable() -> NetworkFeed {
        NetworkFeed(source: nil, loading: nil, connectivity: nil, now: { .now })
    }

    private init(
        source: Source?,
        loading: NetworkCardKind?,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date
    ) {
        self.source = source
        self.loading = loading
        self.connectivity = connectivity
        self.now = now
        shown = source == nil ? .unavailable(NetworkUnavailable(.notVisibleYet)) : nil
        source?.keeper.source.browsers.watch(self) { feed in
            if feed.page == nil {
                feed.publish(nil)
            }
            let keeper = feed.keeper
            return Task { await keeper?.withdraw() }
        }
    }

    /// Whether Network can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once, from no page when
    /// the last read did not answer or was of another day; going out of it drops whatever is being read.
    public func setShown(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        guard shown else {
            source?.reads.drop()
            return
        }
        if hasGivenUp, !isClosed {
            hasGivenUp = false
            self.shown = nil
        }
        read()
    }

    /// Reads what the day has gained while Network can be seen: once a minute.
    public func refresh() {
        if isShown {
            read()
        }
    }

    /// The day has new data: it is read at once while Network can be seen, and not at all otherwise, since coming into
    /// sight reads. It may be called as often as there is new data. A read that is out is let finish, and one more
    /// follows it.
    public func dayHasNewData() {
        if isShown, source?.reads.hasNewData() == true {
            read()
        }
    }

    /// "Show all" was chosen: every place the day lists, or the first of a great many (`LedgerFold.rowsOpened`).
    /// It does nothing where the page has no such button.
    public func showAll() {
        guard case let .list(list) = page, list.fold?.showAll != nil else { return }
        open(true)
    }

    /// Another section was chosen: the list is as it was before "Show all" when the person comes back to it.
    public func fold() {
        open(false)
    }

    /// The day began again: the person's erase of the activity is done, or it is midnight. The page and all that was
    /// kept to make it go at once, whether Network can be seen or not, so that nothing from before is shown, brought
    /// out by "Show all" or held any longer. While Network can be seen the day is read again from its start. Made while
    /// an erase is still to come, the call would read again what is about to go.
    public func dayBeganAgain() {
        guard !isClosed else { return }
        beginAgain()
        refresh()
    }

    /// The window is closing: nothing more is read or published.
    public func close() {
        isClosed = true
        isShown = false
        source?.reads.drop()
        remaking?.cancel()
    }

    public func stopDay() {
        close()
        recording = nil
        beginAgain()
        source = nil
    }

    /// Publishes a read that is still the last one asked for. A whole read can be stale all the same: dropped after it
    /// was made and before the main actor came to it, or made before "Show all" was chosen and come to after it.
    func finish(_ result: LedgerKeeper.Read?, request: Int) {
        guard let reads = source?.reads, reads.finish(request) else { return }
        guard let result else {
            // Told to stop, it would not be the last one asked for: its source gave what it was not asked for.
            giveUp(request, "Destinations: the source gave what it was not asked for, and the read was dropped")
            return
        }
        hasGivenUp = false
        if result.isOpen == isOpen {
            show(result)
        } else {
            remake()
        }
        if reads.takeNewer() {
            read()
        }
    }

    /// Publishes a page the keeper made, unless it was made for the other choice or before the one shown.
    func show(_ made: LedgerKeeper.Read) {
        guard made.isOpen == isOpen, made.number > lastShown else { return }
        if case .list = made.page, source?.keeper.source.browsers.ids.isSubset(of: made.browsers) == false {
            return
        }
        masked = made.browsers
        lastShown = made.number
        publish(made.page)
    }
}

// MARK: - For tests and measurement

extension NetworkFeed {
    /// What keeps the day.
    var keeper: LedgerKeeper? {
        source?.keeper
    }

    /// The last read asked for, and the wait for its limit.
    var reading: Task<Void, Never>? {
        source?.reads.reading
    }

    var limit: Task<Void, Never>? {
        source?.reads.limit
    }

    /// How many reads were started, and how many finished.
    var started: Int {
        source?.reads.started ?? 0
    }

    var finished: Int {
        source?.reads.finished ?? 0
    }
}

// MARK: - Reads

private extension NetworkFeed {
    nonisolated static var log: SightLog {
        SightLog(.presentation)
    }

    /// Lets go of the page and of the day behind it, with whatever was asked for of that day, and goes over to another.
    /// The page goes here and the rest as soon as the keeper has its turn; what is asked of it from now on is of the
    /// new day, so it can bring back nothing of the old one before then either.
    func beginAgain() {
        guard let source else { return }
        source.reads.beginAgain()
        remaking?.cancel()
        hasGivenUp = false
        let (keeper, day) = (source.keeper, source.reads.day)
        beginning = Task { await keeper.begin(day) }
        publish(nil)
    }

    func read() {
        guard let source, !isClosed, recording?.keepsLists != false else { return }
        let recording = recording
        let moment = now()
        if source.reads.isAnotherDate(moment) {
            beginAgain()
        }
        let (keeper, reads, connectivity, isOpen) = (source.keeper, source.reads, connectivity, isOpen)
        let day = reads.day
        reads.ask(at: moment) { [weak self] request in
            let isOffline = await connectivity?.isOffline(moment) ?? false
            guard self != nil, reads.begin(request) else { return }
            let result = await keeper.read(
                at: moment, isOpen: isOpen, isOffline: isOffline, of: day, recording: recording
            ) {
                await reads.moved(request)
            }
            self?.finish(result, request: request)
        } isLate: { [weak self] request in
            self?.giveUp(request, "Destinations: a read did not answer in time and was dropped")
        }
    }

    /// Opens the list or folds it, where it is not so already.
    func open(_ isOpen: Bool) {
        guard isOpen != self.isOpen else { return }
        self.isOpen = isOpen
        remake()
    }

    /// Asks for the page again, made from the ledger held. Hiding the list and a later read leave it alone, since it
    /// asks no source for anything and is soon there. While the day has been told only in part there is none, and the
    /// read that tells the rest gives it.
    func remake() {
        guard let source, !isClosed, !hasGivenUp else { return }
        remaking?.cancel()
        let (keeper, isOpen, day) = (source.keeper, isOpen, source.reads.day)
        remaking = Task { [weak self] in
            let made = await keeper.page(isOpen: isOpen, of: day)
            guard !Task.isCancelled, let made else { return }
            self?.show(made)
        }
    }

    /// Drops a read, and says on the page that the day could not be read. The keeper has the numbers of the rows shown
    /// before, so they are the same rows once a read answers again.
    func giveUp(_ request: Int, _ why: StaticString) {
        guard let source, source.reads.giveUp(request) else { return }
        remaking?.cancel()
        Self.log.error("\(why, privacy: .public)")
        hasGivenUp = true
        publish(.unavailable(NetworkUnavailable(.notRead)))
    }

    func publish(_ new: NetworkPage?) {
        let fallback = recording.map { NetworkPage.unavailable(NetworkUnavailable(title: $0.title, detail: $0.detail)) }
        let new = hasGivenUp ? fallback ?? new : new ?? fallback
        if new != shown {
            shown = new
            published += 1
        }
    }
}
