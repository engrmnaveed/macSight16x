// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI

/// Feeds the main window's Activity section (B3 at 1×; docs/engineering/views.md §13.5) from a source of the day, demo
/// mode's sample day or the store's, the one the Network section reads too, and with none with the Unavailable state
/// alone.
///
/// **When it works.** Only while Activity can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(_:)`, as System
/// follows it: the window open, on screen and not minimized, the app not hidden, Activity selected, the displays awake
/// and the session active): each time it comes into sight, which catches up once on what it missed, at each change of
/// depth while shown, and by one clock (`DayRefresh`), the view's minute tick (`refresh()`) or being told of new data
/// (`dayHasNewData()`). Hidden, it reads and words nothing and keeps what it published; closed (`close()`), it
/// publishes nothing more.
///
/// **What it publishes** follows the Network section's rules (`DayReads`): the last read asked for alone, and a source
/// that takes longer than `partLimit` over a part of the day is dropped, and the page says that the connections could
/// not be read, until the next read answers.
///
/// **When the day begins again** (`dayBeganAgain()`), at an erase and at midnight, the page and all that was worded go
/// at once, and nothing asked for before then is ever shown. A read finds out by itself that the date is another than
/// at the last one.
///
/// **Where the words are made.** Grouping and wording run on `ActivityWording`, off the main actor, which also builds
/// each line's drawn text, so the main actor only compares and publishes a timeline. A burst is worded once per depth
/// and kept with its lines until it changes, or, for a line that reads against the time, until the watermark moves
/// (`ActivityWording`); the view takes the lines as they are and cannot word one. Each read also asks whether the Mac
/// is offline (`ActivityConnectivity`), for F2's Offline banner.
@MainActor
@Observable
public final class ActivityFeed {
    /// How long a source may take over each part of a day before the page says that it could not be read.
    public nonisolated static let partLimit = DayReads.partLimit

    /// What the Activity section shows: `nil` before the first timeline, `.unavailable` with no source, while the
    /// source has no past connections to give and after a read that did not answer.
    public var page: ActivityPage? {
        let current = shown
        return pageValidity?.isCurrent == false ? nil : current
    }

    private var shown: ActivityPage?
    @ObservationIgnored private var pageValidity: ActivityWording.PageValidity?
    @ObservationIgnored private var recording: RecordingNotice?

    public func recordingChanged(_ notice: RecordingNotice?) {
        guard !isClosed, recording != notice else { return }
        recording = notice
        guard source != nil else {
            publish(notice == nil ? ActivityPage(.notVisibleYet) : nil)
            return
        }
        dayBeganAgain()
    }

    /// Whether Activity can be seen, as the window last said.
    public private(set) var isShown = false

    /// How many times Activity came into sight. Each time, and only then, the page chooses anew how its days are told
    /// (`ActivityDayForms`), by hour or not.
    @ObservationIgnored private var showings = 0

    /// Whether the view asks for a newer page once a minute (`refresh()`): while Activity can be seen, where that is
    /// what makes it read, and never with no source, whose one page no read can change.
    public var isRefreshing: Bool {
        isShown && source?.refresh == .everyMinute
    }

    /// A feed's day: what keeps and words it, which of its reads counts, and what makes it read again.
    private struct Source {
        let wording: ActivityWording
        let reads: DayReads
        let refresh: DayRefresh
    }

    /// The day, or `nil` with no source.
    @ObservationIgnored private var source: Source?
    @ObservationIgnored private let connectivity: ActivityConnectivity?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var depth: Depth = .glance
    @ObservationIgnored private var isClosed = false
    /// Whether the page is the one that says the connections could not be read.
    @ObservationIgnored private var hasGivenUp = false
    /// The wording being told that the day began again. Tests wait for it.
    @ObservationIgnored private(set) var beginning: Task<Void, Never>?

    /// How many bursts were worded, and how many timelines were published (differed from the one shown): for tests and
    /// measurement.
    @ObservationIgnored private(set) var burstsWorded = 0
    /// How many events that are not connections were made (views.md §13.12, §13.13): once each, for both depths.
    @ObservationIgnored private(set) var eventsWorded = 0
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed.
    ///
    /// - Parameters:
    ///   - source: Where the day is read, or `nil` when this build has none: the section then shows the Unavailable
    ///     state.
    ///   - sensitiveReads: The reads of a thing a person keeps secret that had happened by a moment, or `nil` where
    ///     nothing tells of them.
    ///   - context: What the sentences are made with. Its reserved names come from the same registry the source named
    ///     its agents by.
    ///   - refresh: What makes it read again while Activity can be seen. It has no default: with it left out, a source
    ///     that tells of new data would be read by two clocks.
    ///   - connectivity: Where the network path's state is read for the Offline banner, or `nil` to read none.
    ///   - now: The source's clock: the demo clock in demo mode.
    public convenience init(
        source: DaySource?,
        sensitiveReads: (@Sendable (Date) -> [SensitiveRead])? = nil,
        context: SentenceContext,
        refresh: DayRefresh,
        connectivity: ActivityConnectivity? = nil,
        now: @escaping @Sendable () -> Date
    ) {
        self.init(
            source: source,
            sensitiveReads: sensitiveReads,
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
        sensitiveReads: (@Sendable (Date) -> [SensitiveRead])? = nil,
        context: SentenceContext,
        refresh: DayRefresh,
        connectivity: ActivityConnectivity?,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void
    ) {
        self.init(
            source: source.map { source in
                Source(
                    wording: ActivityWording(source: source, sensitiveReads: sensitiveReads, context: context),
                    reads: DayReads(calendar: context.formatter.calendar, waitForLimit: waitForLimit),
                    refresh: refresh
                )
            },
            connectivity: connectivity,
            now: now
        )
    }

    /// A feed with no source of connections: "Connections aren't visible yet." alone. It takes no sentence context, so
    /// nothing is read, hashed or parsed to make it.
    public static func unavailable() -> ActivityFeed {
        ActivityFeed(source: nil, connectivity: nil, now: { .now })
    }

    private init(source: Source?, connectivity: ActivityConnectivity?, now: @escaping @Sendable () -> Date) {
        self.source = source
        self.connectivity = connectivity
        self.now = now
        shown = source == nil ? ActivityPage(.notVisibleYet) : nil
        source?.wording.source.browsers.watch(self) { [weak wording = source?.wording] feed in
            // The getter already excludes an old page. Do not hold a timed read up behind drawing.
            Task { @MainActor in
                if feed.pageValidity?.isCurrent == false {
                    feed.shown = nil
                }
            }
            await wording?.withdraw()
        }
    }

    /// Whether Activity can be seen (`SystemPresence.canBeSeen(_:)`). Coming into sight reads once, so what changed
    /// while it could not be seen shows at once, and begins with no page when the last read did not answer; going out
    /// of it drops whatever is being read.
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
        showings += 1
        read()
    }

    /// The depth Activity shows. The lines are worded again at it while Activity can be seen.
    public func setDepth(_ depth: Depth) {
        guard depth != self.depth else { return }
        self.depth = depth
        refresh()
    }

    /// Reads the source again while Activity can be seen: once a minute (`ActivitySectionView`), so the times and the
    /// lines that read against the time move on; only those are worded again (`ActivityWording`). While it cannot be
    /// seen, nothing is read or worded.
    public func refresh() {
        if isShown {
            read()
        }
    }

    /// The day has new data: it is read at once while Activity can be seen, and not at all otherwise, since coming into
    /// sight reads. It may be called as often as there is new data. A read that is out is let finish, and one more
    /// follows it.
    public func dayHasNewData() {
        if isShown, source?.reads.hasNewData() == true {
            read()
        }
    }

    /// The day began again: the person's erase of the activity is done, or it is midnight. The page and all that was
    /// kept to make it go at once, whether Activity can be seen or not, so that nothing from before is shown or held
    /// any longer. While Activity can be seen the day is read again from its start. Made while an erase is still to
    /// come, the call would read again what is about to go.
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
    }

    public func stopDay() {
        close()
        recording = nil
        beginAgain()
        source = nil
    }
}

// MARK: - For tests and measurement

extension ActivityFeed {
    func discardOldWords(staleAnswer: Bool = false) {
        guard staleAnswer || pageValidity?.isCurrent == false else { return }
        publish(nil)
        if isShown {
            read(reword: true)
        }
    }

    /// What keeps the day and words it, for the Now page's lines too (`ActivityFeed+Now.swift`).
    var wording: ActivityWording? {
        source?.wording
    }

    /// Which of its days is the one now, as `wording` numbers them (`DayKeeping`).
    var day: Int {
        source?.reads.day ?? 0
    }

    /// The wait for the limit of the read that is out.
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

    /// Returns once the last read asked for has finished, and those that followed it.
    func settle() async {
        var waited: Task<Void, Never>?
        while let reading = source?.reads.reading, reading != waited {
            waited = reading
            await reading.value
        }
    }
}

// MARK: - Reads

private extension ActivityFeed {
    nonisolated static var log: SightLog {
        SightLog(.presentation)
    }

    /// Lets go of the page and of the day behind it, with whatever was asked for of that day, and goes over to another.
    func beginAgain() {
        guard let source else { return }
        source.reads.beginAgain()
        hasGivenUp = false
        let (wording, day) = (source.wording, source.reads.day)
        beginning = Task {
            await wording.begin(day)
            await wording.retiring?.value
        }
        publish(nil)
    }

    func read(reword: Bool = false) {
        guard let source, !isClosed, recording?.keepsLists != false else { return }
        let recording = recording
        let moment = now()
        if source.reads.isAnotherDate(moment) {
            beginAgain()
        }
        let (wording, reads, connectivity) = (source.wording, source.reads, connectivity)
        let (depth, showing, day) = (depth, showings, reads.day)
        reads.ask(at: moment) { [weak self] request in
            let isOffline = await connectivity?.isOffline(moment) ?? false
            guard self != nil, reads.begin(request) else { return }
            let result = await wording.read(
                at: moment, depth: depth, isOffline: isOffline, showing: showing, of: day,
                recording: recording, reword: reword
            ) {
                await reads.moved(request)
            }
            self?.finish(result, request: request)
        } isLate: { [weak self] request in
            self?.giveUp(request, "Activity: a read did not answer in time and was dropped")
        }
    }

    /// Publishes a read that is still the last one asked for.
    func finish(_ result: ActivityWording.Read?, request: Int) {
        burstsWorded += result?.worded ?? 0
        eventsWorded += result?.eventsWorded ?? 0
        guard let reads = source?.reads, reads.finish(request) else { return }
        guard let result else {
            // Told to stop, it would not be the last one asked for: its source gave what it was not asked for.
            giveUp(request, "Activity: the source gave what it was not asked for, and the read was dropped")
            return
        }
        if result.validity?.isCurrent == false {
            discardOldWords(staleAnswer: true)
            return
        }
        hasGivenUp = false
        pageValidity = result.validity
        publish(result.page)
        if reads.takeNewer() {
            read()
        }
    }

    /// Drops a read, and says on the page that the connections could not be read.
    func giveUp(_ request: Int, _ why: StaticString) {
        guard let source, source.reads.giveUp(request) else { return }
        Self.log.error("\(why, privacy: .public)")
        hasGivenUp = true
        publish(ActivityPage(.notRead))
    }

    func publish(_ new: ActivityPage?) {
        if new == nil || hasGivenUp {
            pageValidity = nil
        }
        let fallback = recording.map { ActivityPage.unavailable($0.line) }
        let new = hasGivenUp ? fallback ?? new : new ?? fallback
        if new != shown {
            shown = new
            published += 1
        }
    }
}
