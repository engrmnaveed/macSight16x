// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// Feeds the main window's Network section (B9, F4; docs/engineering/views.md §15.4), in demo mode from the sample
/// day, and in live mode, where nothing gives the day's connections yet, with the Unavailable state alone. Each read
/// also asks whether the Mac is offline (`ActivityConnectivity`), for F4's banner.
///
/// **When it works.** Only while Network can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(.network)`): when
/// it comes into sight, which catches up once on what it missed, and when asked while shown (`refresh()`, the view's
/// minute tick). Hidden, it reads and words nothing, and keeps the page and the ledger it had; closed (`close()`), it
/// publishes nothing more.
///
/// **What it publishes.** Each read runs off the main actor (`LedgerKeeper`) and waits for no other. Asking for one
/// tells the read that is out to stop, as hiding and closing do, and only the last one asked for is published, and only
/// while the list can still be seen. A page equal to the one shown is not published again.
///
/// **What no source can do** is hold up the page. A read has `readLimit`. After that it is told to stop and dropped,
/// and the page says that the day could not be read, until the next read: a minute later, or when the list is shown
/// again, which begins with no page. A day that comes in parts goes on from the last part it was given, so one too
/// heavy for a single read is there after a few.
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
    /// How long a read may take before the page says that the day could not be read. It is well under the minute
    /// between two reads, so the next read never cuts off a slow one.
    public nonisolated static let readLimit = Duration.seconds(10)

    /// What the Network section shows: `nil` before the first page, `.unavailable` with no source and after a read that
    /// did not answer, and else the day (`NetworkPage`).
    public private(set) var page: NetworkPage?

    /// Which card the day will have, for what stands in its place while there is no page, or `nil` where the source has
    /// not said what it can cover.
    public let loading: NetworkCardKind?

    /// Whether Network can be seen, as the window last said.
    public private(set) var isShown = false

    /// Whether the view asks for a newer page once a minute (`refresh()`): while Network can be seen, and never with no
    /// source, whose one page no read can change.
    public var isRefreshing: Bool {
        isShown && keeper != nil
    }

    /// Keeps the day. Tests ask it what it still has.
    @ObservationIgnored let keeper: LedgerKeeper?
    /// The calendar that says which day a moment is of, as the words' own does, or `nil` with no source.
    @ObservationIgnored private let calendar: Calendar?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let waitForLimit: @Sendable () async -> Void
    @ObservationIgnored private var isClosed = false

    /// How many times the day has begun again: which of the keeper's days is asked for.
    @ObservationIgnored private var day = 0
    /// The date the day was last read on, as the calendar had it then, or `nil` while it was not read. It is not the
    /// moment, whose date changes when the Mac goes to another time zone.
    @ObservationIgnored private var dateRead: DateComponents?
    /// The keeper being told that the day began again. Tests wait for it.
    @ObservationIgnored private(set) var beginning: Task<Void, Never>?

    /// Whether "Show all" was chosen.
    @ObservationIgnored private var isOpen = false
    /// The number of the last page of the keeper's that was shown.
    @ObservationIgnored private var lastShown: UInt64 = 0
    /// The last page asked for from the ledger held. Tests wait for it.
    @ObservationIgnored private(set) var remaking: Task<Void, Never>?

    /// The number of the last read asked for, or a later one once it was dropped: a read with another is stale.
    @ObservationIgnored private var latest = 0
    /// The last read asked for, and the wait for its limit. Tests wait for them.
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    @ObservationIgnored private(set) var limit: Task<Void, Never>?
    /// Whether the page is the one that says the day could not be read.
    @ObservationIgnored private var hasGivenUp = false

    /// How many reads were started, how many finished, and how many pages were published: for tests and measurement.
    @ObservationIgnored private(set) var started = 0
    @ObservationIgnored private(set) var finished = 0
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - source: Where the day's connections are read, or `nil` when this build has none: the section then shows the
    ///     Unavailable state.
    ///   - context: What the words are made with.
    ///   - connectivity: Where the network path's state is read for the Offline banner, or `nil` to read none.
    ///   - now: The source's clock: the demo clock in demo mode.
    public convenience init(
        source: LedgerSource?,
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
        source: LedgerSource?,
        context: SentenceContext,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void
    ) {
        self.init(
            keeper: source.map { LedgerKeeper(source: $0, context: context) },
            loading: source?.card,
            calendar: context.formatter.calendar,
            connectivity: connectivity,
            now: now,
            waitForLimit: waitForLimit
        )
    }

    /// A feed with no source of connections: "Connections aren't visible yet." alone. It takes no sentence context, so
    /// nothing is read, hashed or parsed to make it.
    public static func unavailable() -> NetworkFeed {
        NetworkFeed(
            keeper: nil, loading: nil, calendar: nil, connectivity: nil, now: { .now }, waitForLimit: waitForReadLimit
        )
    }

    private init(
        keeper: LedgerKeeper?,
        loading: NetworkCardKind?,
        calendar: Calendar?,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void
    ) {
        self.keeper = keeper
        self.loading = loading
        self.calendar = calendar
        self.connectivity = connectivity
        self.now = now
        self.waitForLimit = waitForLimit
        page = keeper == nil ? .unavailable(NetworkUnavailable(.notVisibleYet)) : nil
    }

    /// Waits as long as a read may take, on a clock that stands still while the Mac sleeps.
    private nonisolated static func waitForReadLimit() async {
        try? await Task.sleep(for: readLimit, tolerance: .seconds(1), clock: .suspending)
    }

    /// Whether Network can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once, from no page when
    /// the last read did not answer or was of another day; going out of it drops whatever is being read.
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

    /// Reads what the day has gained while Network can be seen: once a minute.
    public func refresh() {
        if isShown {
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
        drop()
        remaking?.cancel()
    }

    /// Publishes a read that is still the last one asked for. A whole read can be stale all the same: dropped after it
    /// was made and before the main actor came to it, or made before "Show all" was chosen and come to after it.
    func finish(_ result: LedgerKeeper.Read?, request: Int) {
        finished += 1
        guard request == latest else { return }
        guard let result else {
            // Told to stop, it would not be the last one asked for: its source gave what it was not asked for.
            giveUp(request, "Destinations: the source gave what it was not asked for, and the read was dropped")
            return
        }
        limit?.cancel()
        hasGivenUp = false
        if result.isOpen == isOpen {
            show(result)
        } else {
            remake()
        }
    }

    /// Publishes a page the keeper made, unless it was made for the other choice or before the one shown.
    func show(_ made: LedgerKeeper.Read) {
        guard made.isOpen == isOpen, made.number > lastShown else { return }
        lastShown = made.number
        publish(made.page)
    }
}

// MARK: - Reads

private extension NetworkFeed {
    nonisolated static var log: SightLog {
        SightLog(.presentation)
    }

    /// Makes whatever is being read stale and tells its source to stop. It never waits for it.
    func drop() {
        latest += 1
        reading?.cancel()
        limit?.cancel()
    }

    /// Lets go of the page and of the day behind it, with whatever was asked for of that day, and goes over to another.
    /// The page goes here and the rest as soon as the keeper has its turn; what is asked of it from now on is of the
    /// new day, so it can bring back nothing of the old one before then either.
    func beginAgain() {
        guard let keeper else { return }
        drop()
        remaking?.cancel()
        hasGivenUp = false
        dateRead = nil
        day += 1
        let day = day
        beginning = Task { await keeper.begin(day) }
        publish(nil)
    }

    /// The date of a moment where the Mac is now, whole, so that the same day of another month is another date.
    func date(of moment: Date) -> DateComponents? {
        calendar?.dateComponents([.era, .year, .month, .day], from: moment)
    }

    func read() {
        guard let keeper, !isClosed else { return }
        let moment = now()
        let date = date(of: moment)
        if let dateRead, dateRead != date {
            beginAgain()
        }
        dateRead = date
        drop()
        let request = latest
        let (connectivity, isOpen, day, waitForLimit) = (connectivity, isOpen, day, waitForLimit)
        reading = Task { [weak self] in
            let isOffline = await connectivity?.isOffline(moment) ?? false
            guard self?.begin(request) == true else { return }
            let result = await keeper.read(at: moment, isOpen: isOpen, isOffline: isOffline, of: day)
            self?.finish(result, request: request)
        }
        limit = Task { [weak self] in
            await waitForLimit()
            guard !Task.isCancelled else { return }
            self?.giveUp(request, "Destinations: a read did not answer in time and was dropped")
        }
    }

    /// Whether a read is still the last one asked for, and so is started.
    func begin(_ request: Int) -> Bool {
        guard request == latest else { return false }
        started += 1
        return true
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
        guard let keeper, !isClosed, !hasGivenUp else { return }
        remaking?.cancel()
        let (isOpen, day) = (isOpen, day)
        remaking = Task { [weak self] in
            let made = await keeper.page(isOpen: isOpen, of: day)
            guard !Task.isCancelled, let made else { return }
            self?.show(made)
        }
    }

    /// Drops a read, and says on the page that the day could not be read. The keeper has the numbers of the rows shown
    /// before, so they are the same rows once a read answers again.
    func giveUp(_ request: Int, _ why: StaticString) {
        guard request == latest else { return }
        drop()
        remaking?.cancel()
        Self.log.error("\(why, privacy: .public)")
        hasGivenUp = true
        publish(.unavailable(NetworkUnavailable(.notRead)))
    }

    func publish(_ new: NetworkPage?) {
        if new != page {
            page = new
            published += 1
        }
    }
}
