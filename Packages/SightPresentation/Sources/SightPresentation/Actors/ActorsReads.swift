// SPDX-License-Identifier: Apache-2.0

import Foundation

/// When a page of who runs now is read, which read of it counts, and for how long what it shows is said to be so now:
/// the rules that Glance's agents and the Now page share (docs/engineering/views.md §16.3).
///
/// - **When.** At each showing, at once when the network path is lost or found, and while the page stays by one clock
///   (`DayRefresh`): a minute of its own, or the one that brings new data, where it is told of that
///   (`dayHasNewData()`). A page that is told waits for that call at an opening too, for a second at most
///   (`GlanceFirstRead`). While Sight is still finding out who runs it is read again soon (`DaySoonAgain`).
/// - **Which.** Only the last one asked for. It has `AgentsFeed.readLimit` to answer in. A call that comes while it is
///   out has one more follow it. None that was asked for before the day began again (`dayBeganAgain()`).
/// - **For how long.** Out of sight nothing is read, and what is a minute old by the time the page is back loads, as
///   at an opening. Where a page is told of new data and nothing newer was read for three minutes (`longestShown`),
///   the same day is worded again as one read too short a way. Closed, it is let go of.
@MainActor
final class ActorsReads<Page: ActorsPage> {
    /// How long after a read was asked for the next one is, in seconds, on the source's clock; and how old what was
    /// shown may be as the page comes back.
    static var interval: TimeInterval {
        60
    }

    /// How long what was read is said to be so now, in seconds, by a page that is read only when it is told to be. It
    /// is longer than any read takes that a call each minute asks for, so it passes only where the calls stopped, or
    /// no read of them is answered.
    static var longestShown: TimeInterval {
        3 * 60
    }

    /// The page these are the reads of, which keeps them.
    weak var page: Page?

    /// The first read's wait for a call.
    let firstRead: GlanceFirstRead

    /// The wait for a read that is soon again.
    let soon: DaySoonAgain

    /// Whether the page can be seen, as it was last told.
    private(set) var isShown = false

    /// The last read asked for, the wait for its limit, and the last wording of a day that got too old. Tests wait for
    /// them.
    private(set) var reading: Task<Void, Never>?
    private(set) var limit: Task<Void, Never>?
    private(set) var wordingAgain: Task<Void, Never>?

    /// How many reads were asked for: for tests and measurement.
    private(set) var started = 0

    private let refresh: DayRefresh
    private let now: @Sendable () -> Date
    private let waitForLimit: @Sendable () async -> Void

    /// The moment that what is shown is of, or `nil` while it loads.
    private var shownMoment: Date?
    /// The read that is shown, until its day is worded again as one too old, or `nil` with none.
    private var shown: Page.Read?

    /// When the last read was asked for, or `nil` when there is none, when it was dropped before it answered, or when
    /// new data came after it that nothing has read.
    private var asked: Date?
    /// Whether new data came while a read was out, so that another has to follow it.
    private var hasNewer = false
    /// The number of the last read asked for, or a later one once it was dropped: a read with another is stale.
    private var latest = 0
    private var isReading = false

    /// Makes the reads of a page, which it is given next (`page`). Nothing is read until the page shows.
    ///
    /// - Parameters:
    ///   - refresh: What makes it read again while the page stays.
    ///   - now: The source's clock.
    ///   - waitForLimit: Returns once a read's limit has passed, or when its task is cancelled.
    ///   - waitForCall: The same for the first read's wait for a call.
    ///   - waitForSoon: The same once so much time has passed, before a read that is soon again.
    init(
        refresh: DayRefresh,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void,
        waitForCall: @escaping @Sendable () async -> Void,
        waitForSoon: @escaping @Sendable (Duration) async -> Void
    ) {
        self.refresh = refresh
        self.now = now
        self.waitForLimit = waitForLimit
        firstRead = GlanceFirstRead(waitForLimit: waitForCall)
        soon = DaySoonAgain(wait: waitForSoon)
    }

    // MARK: - What the page tells

    /// The page is about to show. The first read of one that is told of new data waits from here on for that call. One
    /// with a minute of its own is read as it shows.
    func open() {
        guard refresh == .whenTold else { return }
        firstRead.begin { [weak self] in self?.readFirst() }
    }

    /// Whether what was shown is too old to be there as the page comes back.
    var isOld: Bool {
        shownMoment.map { Self.isPast($0, by: Self.interval, at: now()) } ?? false
    }

    /// The page comes back, and reads something else before `show(isChanged:)`: what is too old loads from here on, so
    /// that the first frame does not say it of now.
    func letGoOfWhatIsOld() {
        if isOld {
            load()
        }
    }

    /// The page shows, or is built again while it does. It is read if it has to be, and this returns at once.
    /// `isChanged` is whether the network path was lost or found since the last time.
    func show(isChanged: Bool) {
        let isBack = !isShown
        isShown = true
        // While the first read waits, the Mac being offline is no reason to read before it.
        guard !firstRead.isAwaited else { return }
        if isBack {
            letGoOfWhatIsOld()
        }
        let moment = now()
        if let shownMoment, refresh == .whenTold, Self.isPast(shownMoment, by: Self.longestShown, at: moment) {
            wordAgain(asOf: max(moment, shownMoment.addingTimeInterval(Self.longestShown)))
        }
        let isPast = asked.map {
            Self.isPast($0, by: Self.interval, at: moment) && (isBack || refresh == .everyMinute)
        } ?? true
        if isPast || isChanged {
            read(at: moment)
        }
    }

    /// The day has new data: it is read at once while the page shows, and not at all otherwise.
    ///
    /// A read that is out is let finish, since one that takes longer than the time between two calls would never be
    /// shown, and one more follows it. What comes out of sight is read as the page comes back. The first call after
    /// the page began to open is the one its first read waits for, also where the page is still to show.
    func dayHasNewData() {
        if firstRead.isAwaited {
            firstRead.end()
            readFirst()
        } else if !isShown {
            asked = nil
        } else if isReading {
            hasNewer = true
        } else {
            readNow()
        }
    }

    /// The person asked for something that only another read gives.
    func readNow() {
        read(at: now())
    }

    /// The day began again: the person's erase of the activity is done, or it is midnight. What is shown goes at once,
    /// whether the page can be seen or not, and nothing that was asked for before is shown. While it shows it is read
    /// again.
    func dayBeganAgain() {
        drop()
        soon.stop()
        asked = nil
        load()
        if isShown, !firstRead.isAwaited {
            readNow()
        }
    }

    /// The page is out of sight: whatever is being read is dropped, to be read again when it is back, and what was
    /// shown is kept for a minute from when it was so. What was to be read again soon is read as it is back.
    func hide() {
        isShown = false
        if isReading || soon.waiting != nil {
            asked = nil
        }
        soon.stop()
        drop()
    }

    /// The page closed: nothing of what it showed is kept.
    func close() {
        firstRead.end()
        hide()
        load()
        asked = nil
    }

    // MARK: - Reads

    /// Whether so many seconds have passed since an earlier moment, or the clock was set back by as much.
    private static func isPast(_ earlier: Date, by seconds: TimeInterval, at moment: Date) -> Bool {
        abs(moment.timeIntervalSince(earlier)) >= seconds
    }

    /// Lets go of what was shown, which then loads.
    private func load() {
        shownMoment = nil
        letGoOfDay()
        page?.load()
    }

    /// Makes whatever is being read stale and tells its source to stop. It never waits for it.
    private func drop() {
        latest += 1
        isReading = false
        hasNewer = false
        reading?.cancel()
        limit?.cancel()
    }

    /// The first read of an opening waits no longer. With the page still to come, `show(isChanged:)` reads.
    private func readFirst() {
        guard isShown, asked == nil else { return }
        readNow()
    }

    private func read(at moment: Date) {
        guard let work = page?.work(at: moment) else { return }
        drop()
        asked = moment
        isReading = true
        started += 1
        let (request, waitForLimit) = (latest, waitForLimit)
        reading = Task { [weak self] in
            let read = await work()
            self?.finish(read, request: request)
        }
        limit = Task { [weak self] in
            await waitForLimit()
            guard !Task.isCancelled else { return }
            self?.giveUp(request)
        }
    }

    /// Shows a read that is still the last one asked for, or gives it up where the day could not be read.
    private func finish(_ read: Page.Read?, request: Int) {
        guard request == latest else { return }
        guard let read else {
            giveUp(request)
            return
        }
        isReading = false
        limit?.cancel()
        letGoOfDay()
        shownMoment = asked
        shown = read
        page?.finished(read)
        soon.shown(mayChangeSoon: page?.mayChangeSoon(read) ?? false) { [weak self] in self?.dayHasNewData() }
        if hasNewer {
            readNow()
        }
    }

    /// What is shown is too old to be said of now. Its day is worded once more, as of a moment by which it counts as
    /// read too short a way. That reads nothing, and a read that is out goes on: what it gives takes the place of this.
    private func wordAgain(asOf moment: Date) {
        guard let shown, let work = page?.work(again: shown, at: moment) else { return }
        letGoOfDay()
        wordingAgain = Task { [weak self] in
            let read = await work()
            guard !Task.isCancelled else { return }
            self?.page?.wordedAgain(read)
        }
    }

    /// Lets go of the day that what is shown was worded from, so that it is not worded again.
    private func letGoOfDay() {
        shown = nil
        wordingAgain?.cancel()
    }

    /// Drops a read that is still out when its limit has passed, or that could not be made, and has the page say so.
    private func giveUp(_ request: Int) {
        guard request == latest else { return }
        let readsAgain = hasNewer
        drop()
        soon.stop()
        letGoOfDay()
        shownMoment = asked
        page?.gaveUp()
        if readsAgain {
            readNow()
        }
    }
}
