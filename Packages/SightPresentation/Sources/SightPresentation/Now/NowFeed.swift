// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// Feeds the Now section of the main window (B1; docs/engineering/views.md §16.5): in demo mode from the sample day,
/// and in live mode, where nothing reads connections yet, with "Connections aren't visible yet." over the vitals.
///
/// While visible, read vitals every second and let ActorsReads decide when to read the day.
/// While hidden, keep the page for a minute. Closing the window drops it.
///
/// Each read publishes the page and status together. The vitals change separately each second.
/// Only an outstanding prompt gives a status while the day loads (`holdPromptStands(_:)`).
///
/// **The last look** is told each read that is shown, and that the person looks no longer when Now goes out of sight or
/// closes (`NowLastLook`).
@MainActor
@Observable
public final class NowFeed {
    /// What a read of the day told, or what stands in its place.
    struct Told {
        var validity: BrowserSessions.Edition?
        var budget: LookBudget?
        var header: GlanceActorsHeader?
        var newestNotable: Date?
        var content: NowPage.Content
    }

    /// The page and the vitals published last.
    private var lastPage: Masked<NowPage>
    private var lastVitals: NowVitals

    /// When the day is read, and which read counts.
    @ObservationIgnored let reads: ActorsReads<NowFeed>

    /// Where the day is read from, or `nil` in a build that reads no connections. It is asked for once, when Now first
    /// shows or something first waits for the person, so that nothing is made of a day nobody looks at.
    @ObservationIgnored private(set) var source: (@MainActor () -> Source?)?
    @ObservationIgnored private(set) var wording: NowWording?
    @ObservationIgnored private(set) var recording: RecordingNotice?
    /// When the person last looked. The tests of the app ask that the feed of every window has the run's one.
    @ObservationIgnored let lastLook: NowLastLook
    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored private let claimOnBoard: @MainActor (AttentionBoard.Claim) -> Void
    @ObservationIgnored private let waitForTurn: @Sendable () async -> Void

    /// The heading of the kind of day that was read last, which the rows that load have too.
    @ObservationIgnored private(set) var heading: NowActorsHeading
    @ObservationIgnored var told: Told
    @ObservationIgnored var answered: LookBudget.Answer?
    @ObservationIgnored var active: LookBudget?
    /// The numbers of the rows of the read published last.
    @ObservationIgnored var identities = AgentsIdentities()

    /// The moment of the vitals published last, and the network path as they had it.
    @ObservationIgnored private var vitalsMoment: Date
    @ObservationIgnored private var connectivity: NetworkConnectivity?
    /// What waits for the person now, or `nil` for nothing.
    @ObservationIgnored private var holds: StatusFacts.Holds?

    /// When Now came into sight, or `nil` while it is out of it.
    @ObservationIgnored private var shownAt: Date?
    /// Whether it has been in sight since the window opened.
    @ObservationIgnored private var hasShown = false
    /// The sources its tiles have: the meter's three, and once they were read the fourth tile's.
    @ObservationIgnored private var tileSources = MeterSources.all
    @ObservationIgnored private var claimed = AttentionBoard.Claim.none
    /// The second's turns, while Now is in sight. Tests ask whether they were begun again.
    @ObservationIgnored private(set) var turns: Task<Void, Never>?
    /// Counts the times that turns began or ended. What was read of the vitals before the last of them is not shown.
    @ObservationIgnored private var generation = 0

    /// The last time that what was grouped for the lines since the look was let go of. Tests wait for it.
    @ObservationIgnored var lettingGo: Task<Void, Never>?

    /// How many pages were published, and how many times the vitals were read: for tests and measurement.
    @ObservationIgnored private(set) var published = 0
    @ObservationIgnored private(set) var vitalsBuilt = 0

    /// Makes a feed that reads nothing until Now shows. The app makes it with `VitalsWiring.makeNowFeed`.
    ///
    /// The window supplies its own clock, vitals and Activity feed, and the run's shared look.
    /// Tests control the first call, refreshes and deadlines through the four waits.
    init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        claim: @escaping @MainActor (AttentionBoard.Claim) -> Void,
        lastLook: NowLastLook,
        isOfLooks: Bool,
        refresh: DayRefresh,
        waitForTurn: @escaping @Sendable () async -> Void = NowFeed.waitForTurn,
        waitForLimit: @escaping @Sendable () async -> Void = AgentsFeed.waitForReadLimit,
        waitForCall: @escaping @Sendable () async -> Void = GlanceFirstRead.waitForLimit,
        waitForSoon: @escaping @Sendable (Duration) async -> Void = DaySoonAgain.wait(for:),
        source: (@MainActor () -> Source?)?
    ) {
        let heading: NowActorsHeading = isOfLooks ? .runningNow : .workingNow
        self.provider = provider
        self.now = now
        claimOnBoard = claim
        self.lastLook = lastLook
        self.heading = heading
        self.waitForTurn = waitForTurn
        self.source = source
        let moment = now()
        told = Told(content: source == nil ? Self.notVisible : .loading(heading))
        lastPage = Masked(nil)
        lastVitals = .notRead(at: moment)
        vitalsMoment = moment
        reads = ActorsReads(
            refresh: refresh, now: now, waitForLimit: waitForLimit, waitForCall: waitForCall, waitForSoon: waitForSoon
        )
        reads.page = self
        lastPage = Masked(made)
    }

    /// The status, and what stands between it and the vitals.
    ///
    /// The window can draw it a moment before it tells the feed that Now is back in sight. So out of sight, what is a
    /// minute old is not there any more, and that first frame says only what is known then.
    public var page: NowPage {
        // Read whatever is given, so that a view that draws now hears of the next one.
        guard let last = lastPage.current else {
            return NowPage(status: nil, content: recording.map { .unavailable($0.line) } ?? .loading(heading))
        }
        return isAway ? made : last
    }

    /// The vitals along the bottom, by the same rule out of sight.
    public var vitals: NowVitals {
        let last = lastVitals
        return isAway && areVitalsOld ? .notRead(at: now()) : last
    }

    /// Whether the status is known. While the day loads it is not, unless something waits for the person: that is said
    /// first and rests on no read, so it never waits for one.
    public var isStatusKnown: Bool {
        page.status != nil
    }
}

// MARK: - What the window tells it

public extension NowFeed {
    /// Whether Now can be seen (`SystemPresence.canBeSeen(_:)`).
    func setShown(_ shown: Bool) {
        guard shown == isAway else { return }
        if shown {
            show()
        } else {
            hide()
        }
    }

    /// Takes whether the hold prompt's window stands, as Glance does (`GlanceFeed.holdPromptStands(_:)`), so that the
    /// status never says that all is quiet beside it.
    func holdPromptStands(_ stands: Bool) {
        holds = .whilePromptStands(stands)
        if stands {
            askForSource()
        }
        say()
    }

    /// The window is closing: nothing more is read or claimed, and nothing of what was shown is kept.
    func close() {
        hide()
        reads.close()
        hasShown = false
        letGoOfVitals()
        connectivity = nil
    }

    func dayBeganAgain() {
        if active === lastLook.budget {
            lastLook.forget()
        }
        answered = nil
        if let active {
            _ = active.leave(self)
            self.active = nil
        }
        identities.endRead()
        reads.dayBeganAgain()
    }

    func stopDay() {
        close()
        recording = nil
        dayBeganAgain()
        source = nil
        wording = nil
    }

    func recordingChanged(_ notice: RecordingNotice?) {
        guard notice != recording else { return }
        answered = nil
        recording = notice
        wording?.recording = notice
        reads.dayBeganAgain()
    }
}

// MARK: - In sight and out of it

extension NowFeed {
    /// Whether Now is out of sight.
    private var isAway: Bool {
        shownAt == nil
    }

    /// Whether the tiles are too old to be there as Now comes back, by the rule that the rows have.
    private var areVitalsOld: Bool {
        abs(now().timeIntervalSince(vitalsMoment)) >= ActorsReads<NowFeed>.interval
    }

    private func show() {
        shownAt = now()
        askForSource()
        if !hasShown {
            hasShown = true
            if wording != nil {
                reads.open()
            }
        }
        // Nothing is read in this turn, so what was said a minute ago and more would stand there until it is.
        if areVitalsOld {
            letGoOfVitals()
            connectivity = nil
        }
        reads.letGoOfWhatIsOld()
        say()
        claim(AttentionBoard.Claim(sources: tileSources))
        takeTurns()
    }

    private func hide() {
        shownAt = nil
        answered = nil
        generation += 1
        turns?.cancel()
        turns = nil
        claim(.none)
        reads.hide()
        guard let budget = active else { return }
        active = nil
        if budget.leave(self), budget === lastLook.budget {
            lastLook.ended()
        }
        if let activity = wording?.source.activity {
            lettingGo = Task { await activity.letGoOfNewestLines(for: budget) }
        }
    }

    /// Asks for the source, once.
    private func askForSource() {
        guard let source else { return }
        self.source = nil
        wording = source().map { NowWording(source: $0, recording: recording) }
        let browsers = wording?.source.activity.browsers ?? wording?.source.agents.browsers
        browsers?.watch(lastLook, beforePages: true) { look, keep in look.begin(keepingLook: keep) }
        browsers?.watch(self) { feed, _ in feed.dayBeganAgain() }
        if wording == nil {
            told = Told(content: recording.map { .unavailable($0.line) } ?? Self.notVisible)
        }
        say()
    }

    /// Reads the vitals now, and again at each turn, until Now goes out of sight.
    private func takeTurns() {
        generation += 1
        turns?.cancel()
        turns = Task { [weak self, waitForTurn] in
            while !Task.isCancelled {
                await self?.build()
                await waitForTurn()
            }
        }
    }

    /// Reads the vitals, and then has the day read if it is to be, with the network path as they have it.
    private func build() async {
        guard let shownAt else { return }
        let current = generation
        let readings = await GlanceReadings.read(from: provider, now: now, openedAt: shownAt)
        // Out of sight, or the hour erased, while it read: these are not the ones to show.
        guard generation == current else { return }
        vitalsBuilt += 1
        tileSources = MeterSources.all.union([readings.fourthSource])
        claim(AttentionBoard.Claim(sources: tileSources))
        publish(NowVitals(tiles: readings.tiles, now: readings.now))
        let wasOffline = isOffline
        connectivity = readings.connectivity
        reads.show(isChanged: isOffline != wasOffline)
        say()
    }

    var isOffline: Bool {
        connectivity == .notConnected
    }

    /// Publishes the vitals where they changed.
    private func publish(_ next: NowVitals) {
        vitalsMoment = next.now
        if next != lastVitals {
            lastVitals = next
        }
    }

    /// The tiles say that they were not read yet.
    private func letGoOfVitals() {
        publish(.notRead(at: now()))
    }

    private func claim(_ claim: AttentionBoard.Claim) {
        guard claim != claimed else { return }
        claimed = claim
        claimOnBoard(claim)
    }
}

extension NowFeed: HourHolder {
    /// The tiles go with the hour they were read from. In sight they are read again at once.
    func hourErased() {
        letGoOfVitals()
        if !isAway {
            takeTurns()
        }
    }
}

// MARK: - The page

extension NowFeed {
    /// What stands in the place of the agents and the lines where no connection is read.
    static let notVisible = NowPage.Content.unavailable(GlanceNotice.notVisibleYet.text.text)

    /// The page by the last read, the network path as the vitals had it last and what waits for the person now. Out of
    /// sight it goes by neither of the first two once they are a minute old.
    private var made: NowPage {
        let told = isAway && reads.isOld ? Told(content: .loading(heading)) : told
        if let recording, case .loading = told.content {
            return NowPage(status: nil, content: .unavailable(recording.line))
        }
        let isLoading = told.content == .loading(heading)
        // The words for what waits are made with the source's context, so with none there are none.
        guard !isLoading || (holds != nil && wording != nil) else { return NowPage(status: nil, content: told.content) }
        return NowPage(
            status: GlanceStatus(
                told.header,
                in: .window,
                connectivity: isAway && areVitalsOld ? nil : connectivity,
                holds: holds,
                newestNotable: told.newestNotable,
                now: now(),
                context: wording?.source.context
            ),
            content: told.content
        )
    }

    /// Publishes the page where it changed.
    func say() {
        let next = made
        guard next != lastPage.current || lastPage.edition?.isCurrent == false else { return }
        lastPage = Masked(next, told.validity)
        published += 1
    }

    /// Shows the words of a read in one turn.
    func say(_ read: NowWording.Read) {
        told = Told(
            validity: read.edition, budget: read.budget, header: read.header,
            newestNotable: read.newestNotable, content: read.content
        )
        if case let .listed(day) = read.content {
            heading = day.actors.heading.ofNow
            if read.budget.moment != nil, read.budget.exhausted, let lines = day.lines, lines.unavailable == nil {
                replaceLines(for: read.budget)
                return
            }
        }
        say()
    }
}
