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
/// **When it works.** Only while Now can be seen (`setShown(_:)`, from `SystemPresence.canBeSeen(_:)`, as every section
/// follows it). It then claims the sources of its four tiles, reads them each second, and has the day read by the rules
/// that Glance's agents have too (`ActorsReads`). Out of sight it claims nothing, reads nothing and keeps what it
/// showed; closed (`close()`), it lets go of all of it. There is one clock, the second's: whether the day is to be read
/// again is asked at each of its turns, and the view need not ask.
///
/// **What it publishes.** `page` in one turn for each read: the status, the rows, the lines and the line under them are
/// of one moment, so the status never says less or more than the rest. `vitals` apart from it, since they change each
/// second and the page seldom does.
///
/// **The status waits for no read where it rests on none.** While the day loads it is not known, but for one case: what
/// waits for the person is said first and stands at once (`holdPromptStands(_:)`).
///
/// **The last look** is told each read that is shown, and that the person looks no longer when Now goes out of sight or
/// closes (`NowLastLook`).
@MainActor
@Observable
public final class NowFeed {
    /// What makes the day be read again while Now stays in sight.
    public typealias Refresh = GlanceActorsFeed.Refresh

    /// Where the day is read from, and what its words are made with.
    public struct Source: Sendable {
        let agents: AgentsSource
        let activity: ActivityFeed
        let context: SentenceContext

        /// Pairs the agents' source with the window's own Activity feed, whose words the lines are taken from, and the
        /// context of the words, whose reserved names come from the registry the source named its agents by.
        public init(_ agents: AgentsSource, activity: ActivityFeed, context: SentenceContext) {
            self.agents = agents
            self.activity = activity
            self.context = context
        }
    }

    /// The status, and what stands between it and the vitals.
    public private(set) var page: NowPage

    /// The vitals along the bottom.
    public private(set) var vitals: NowVitals

    /// When the day is read, and which read counts.
    @ObservationIgnored let reads: ActorsReads<NowFeed>

    /// Where the day is read from, or `nil` in a build that reads no connections. It is asked for once, when Now first
    /// shows or something first waits for the person, so that nothing is made of a day nobody looks at.
    @ObservationIgnored private var source: (@MainActor () -> Source?)?
    @ObservationIgnored private var wording: NowWording?
    @ObservationIgnored private let lastLook: NowLastLook
    @ObservationIgnored private let provider: any VitalsProvider
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let claimOnBoard: @MainActor (AttentionBoard.Claim) -> Void
    @ObservationIgnored private let waitForTurn: @Sendable () async -> Void

    /// The heading of the kind of day that was read last, which the rows that load have too.
    @ObservationIgnored private var heading: NowActorsHeading
    @ObservationIgnored private var content: NowPage.Content

    // Of the read published last.
    @ObservationIgnored private var header: GlanceActorsHeader?
    @ObservationIgnored private var newestNotable: Date?
    @ObservationIgnored private var identities = AgentsIdentities()

    /// The network path as the vitals had it last.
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
    @ObservationIgnored private(set) var lettingGo: Task<Void, Never>?

    /// How many pages were published, and how many times the vitals were read: for tests and measurement.
    @ObservationIgnored private(set) var published = 0
    @ObservationIgnored private(set) var vitalsBuilt = 0

    /// Makes a feed that reads nothing until Now shows. The app makes it with `VitalsWiring.makeNowFeed`.
    ///
    /// - Parameters:
    ///   - provider: Where the vitals are read from.
    ///   - now: The clock of the vitals and of the day: the demo clock in demo mode.
    ///   - claim: Tells what Now shows, for as long as it can be seen.
    ///   - lastLook: When the person last looked, which outlives this feed.
    ///   - isOfLooks: Whether the source only looks at connections now and then (`ListedDay.isOfLooks`), for the
    ///     heading over what loads. Every read says so itself.
    ///   - refresh: What makes the day be read again while Now stays in sight.
    ///   - waitForTurn: Returns once the vitals are to be read again, or when its task is cancelled.
    ///   - waitForLimit: Returns once a read's limit has passed, or when its task is cancelled.
    ///   - waitForCall: The same for the first read's wait for a call.
    ///   - source: Where the day is read from, or `nil` where it cannot be: Now then says that connections aren't
    ///     visible.
    init(
        provider: any VitalsProvider,
        now: @escaping @Sendable () -> Date,
        claim: @escaping @MainActor (AttentionBoard.Claim) -> Void,
        lastLook: NowLastLook,
        isOfLooks: Bool,
        refresh: Refresh,
        waitForTurn: @escaping @Sendable () async -> Void = NowFeed.waitForTurn,
        waitForLimit: @escaping @Sendable () async -> Void = AgentsFeed.waitForReadLimit,
        waitForCall: @escaping @Sendable () async -> Void = GlanceFirstRead.waitForLimit,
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
        content = source == nil ? Self.notVisible : .loading(heading)
        page = NowPage(status: nil, content: .loading(heading))
        vitals = .notRead(at: now())
        reads = ActorsReads(refresh: refresh, now: now, waitForLimit: waitForLimit, waitForCall: waitForCall)
        reads.page = self
        page = made
    }

    /// Whether the status is known. While the day loads it is not, unless something waits for the person: that is said
    /// first and rests on no read, so it never waits for one.
    public var isStatusKnown: Bool {
        page.status != nil
    }
}

// MARK: - What the window and the source's side tell it

public extension NowFeed {
    /// Whether Now can be seen (`SystemPresence.canBeSeen(_:)`).
    func setShown(_ shown: Bool) {
        guard shown != (shownAt != nil) else { return }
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

    /// The day has new data. It may be called as often as there is, whatever the window shows (`ActorsReads`).
    func dayHasNewData() {
        reads.dayHasNewData()
    }

    /// The window is closing: nothing more is read or claimed, and nothing of what was shown is kept.
    func close() {
        hide()
        reads.close()
        hasShown = false
        connectivity = nil
        vitals = .notRead(at: now())
    }
}

// MARK: - In sight and out of it

extension NowFeed {
    private func show() {
        let moment = now()
        shownAt = moment
        askForSource()
        if !hasShown {
            hasShown = true
            if wording != nil {
                reads.open()
            }
        }
        // What the tiles said a minute ago and more is not said of now, as with the rows.
        if abs(moment.timeIntervalSince(vitals.now)) >= ActorsReads<NowFeed>.interval {
            vitals = .notRead(at: moment)
        }
        claim(AttentionBoard.Claim(sources: tileSources))
        takeTurns()
    }

    private func hide() {
        shownAt = nil
        generation += 1
        turns?.cancel()
        turns = nil
        claim(.none)
        reads.hide()
        lastLook.ended()
        if let activity = wording?.source.activity {
            lettingGo = Task { await activity.letGoOfNewestLines() }
        }
    }

    /// Asks for the source, once.
    private func askForSource() {
        guard let source else { return }
        self.source = nil
        wording = source().map { NowWording(source: $0) }
        if wording == nil {
            content = Self.notVisible
        }
        say()
    }

    /// Returns after a second, or when its task is cancelled.
    nonisolated static func waitForTurn() async {
        try? await Task.sleep(for: .seconds(1))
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
        let next = NowVitals(tiles: readings.tiles, now: readings.now)
        if next != vitals {
            vitals = next
        }
        let wasOffline = isOffline
        connectivity = readings.connectivity
        reads.show(isChanged: isOffline != wasOffline)
        say()
    }

    private var isOffline: Bool {
        connectivity == .notConnected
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
        vitals = .notRead(at: now())
        if shownAt != nil {
            takeTurns()
        }
    }
}

// MARK: - The page

extension NowFeed {
    /// What stands in the place of the agents and the lines where no connection is read.
    private static let notVisible = NowPage.Content.unavailable(GlanceNotice.notVisibleYet.text.text)

    /// The page by the last read, the network path as the vitals had it last and what waits for the person now.
    private var made: NowPage {
        let isLoading = if case .loading = content {
            true
        } else {
            false
        }
        // The words for what waits are made with the source's context, so with none there are none.
        guard !isLoading || (holds != nil && wording != nil) else { return NowPage(status: nil, content: content) }
        return NowPage(
            status: GlanceStatus(
                header,
                in: .window,
                connectivity: connectivity,
                holds: holds,
                newestNotable: newestNotable,
                now: now(),
                context: wording?.source.context
            ),
            content: content
        )
    }

    /// Publishes the page where it changed.
    private func say() {
        let next = made
        guard next != page else { return }
        page = next
        published += 1
    }

    /// Shows the words of a read in one turn.
    private func say(_ read: NowWording.Read) {
        (header, newestNotable, content) = (read.header, read.newestNotable, read.content)
        if case let .listed(day) = read.content {
            heading = day.actors.heading.ofNow
        }
        say()
    }
}

// MARK: - Its reads

extension NowFeed: ActorsPage {
    func work(at moment: Date) -> (@Sendable () async -> NowWording.Read)? {
        guard let wording else { return nil }
        let given = given
        return { await wording.read(at: moment, given) }
    }

    func work(again read: NowWording.Read, at moment: Date) -> (@Sendable () async -> NowWording.Read)? {
        guard let wording else { return nil }
        let given = given
        return { await wording.words(again: read, at: moment, given) }
    }

    private var given: NowWording.Given {
        NowWording.Given(isOffline: isOffline, identities: identities, lastLook: lastLook.moment)
    }

    func load() {
        guard wording != nil else { return }
        (header, newestNotable, content) = (nil, nil, .loading(heading))
        say()
    }

    /// The numbers of the rows are kept for the next read, and the person has seen as far as this one goes.
    func finished(_ read: NowWording.Read) {
        identities = read.identities
        say(read)
        lastLook.showed(connectionsReadThrough: read.shownThrough, at: read.moment)
    }

    /// It is of a read that was shown already, so it is no look of its own.
    func wordedAgain(_ read: NowWording.Read) {
        say(read)
    }

    func gaveUp() {
        NowLog.readDropped()
        (header, newestNotable, content) = (nil, nil, .unavailable(GlanceNotice.notRead.text.text))
        say()
    }
}
