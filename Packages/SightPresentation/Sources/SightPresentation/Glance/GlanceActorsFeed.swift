// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain
import SightUI
import SightVitals

/// Feeds what stands under Glance's strip, the agents and what else is online, and what its header says of them
/// (docs/engineering/views.md §16.3): in demo mode from the sample day, and in live mode, where nothing reads
/// connections yet, with "Connections aren't visible yet." alone.
///
/// **When it reads** and how long a read counts are the rules that the Now page has too (`ActorsReads`). `GlanceFeed`
/// tells it at each build of the strip that the strip shows (`show(_:)`), with the network path as its header has it.
/// While a dropdown shows it reads nothing and keeps what it had (`hide()`), for a minute. Closed, it lets go of all of
/// it (`close()`), so that Glance never opens on what was so an hour ago.
///
/// **What it publishes.** Each read runs off the main actor (`GlanceActorsWording`), and its rows and its header are
/// said in one turn. After a read that did not answer in time Glance says that the connections could not be read, until
/// the next one.
///
/// **The part that is open** is one at most. A row's places are read only for the row that is opened, so the row opens
/// once they are there; the line for what else is online opens at once.
@MainActor
@Observable
public final class GlanceActorsFeed {
    /// What stands under the strip.
    private var shown: Masked<GlanceActors>
    public var actors: GlanceActors {
        shown.current ?? recording.map { .unavailable($0.line) } ?? .loading(heading)
    }

    /// Told that a read was published, in the same turn, so that the header never says less or more than the rows.
    @ObservationIgnored var onRead: (() -> Void)?

    /// What waits for the person now, or `nil` for nothing. The header says it before anything else.
    var holds: StatusFacts.Holds?

    /// Whether the header has its sentence. While the agents load it has none, unless something waits for the person:
    /// that is said first and rests on no read, so it never waits for one.
    public var isStatusKnown: Bool {
        if case .loading = actors {
            holds != nil
        } else {
            true
        }
    }

    /// When the day is read, and which read counts.
    @ObservationIgnored let reads: ActorsReads<GlanceActorsFeed>

    /// Where the day is read from and what its words are made with, or `nil` in a build that reads no connections. It
    /// is asked for once, when the strip first shows, so that nothing is read of a day nobody looks at.
    @ObservationIgnored private var source: (@MainActor () -> Source?)?
    @ObservationIgnored private var wording: GlanceActorsWording?
    @ObservationIgnored private var recording: RecordingNotice?
    @ObservationIgnored private let now: @Sendable () -> Date

    /// The heading of the kind of day that was read last, which the rows that load have too.
    @ObservationIgnored private var heading: GlanceActorsHeading

    // Of the read published last.
    @ObservationIgnored private var header: GlanceActorsHeader?
    @ObservationIgnored private var identities = AgentsIdentities()
    @ObservationIgnored private var opened: GlanceActorsWording.Opened?

    /// The network path as the strip read it last.
    @ObservationIgnored private var connectivity: NetworkConnectivity?
    /// The part the person asked for, which opens once it can.
    @ObservationIgnored private var wanted: GlanceDisclosure?

    /// How many values were published: for tests and measurement.
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed that reads nothing until the strip shows.
    ///
    /// - Parameters:
    ///   - isOfLooks: Whether the source only looks at connections now and then (`ListedDay.isOfLooks`), for the
    ///     heading over what loads. Every read says so itself. It has no default: with it left out, such a day would
    ///     load under "Active now".
    ///   - refresh: What makes it read again while the strip stays: a minute of its own by the source's clock, which
    ///     stands still in demo mode, or `dayHasNewData()` alone. Whoever makes it so calls that at each opening too,
    ///     since the first read waits for the call, a second at most. It has no default either: with it left out, a
    ///     source that tells of new data would be read by two clocks.
    ///   - now: The source's clock: the demo clock in demo mode.
    ///   - source: Where the day is read, or `nil` where it cannot be: Glance then says that connections aren't
    ///     visible.
    public convenience init(
        isOfLooks: Bool,
        refresh: DayRefresh,
        now: @escaping @Sendable () -> Date,
        source: @escaping @MainActor () -> Source?
    ) {
        self.init(
            isOfLooks: isOfLooks,
            refresh: refresh,
            now: now,
            waitForLimit: AgentsFeed.waitForReadLimit,
            source: source
        )
    }

    /// The same, with what the wait for a read's limit is, the first read's for a call, and the one for a read that is
    /// soon again: a test passes ones it ends itself.
    init(
        isOfLooks: Bool,
        refresh: DayRefresh,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void,
        waitForCall: @escaping @Sendable () async -> Void = GlanceFirstRead.waitForLimit,
        waitForSoon: @escaping @Sendable (Duration) async -> Void = DaySoonAgain.wait(for:),
        source: (@MainActor () -> Source?)?
    ) {
        let heading: GlanceActorsHeading = isOfLooks ? .runningNow : .activeNow
        self.heading = heading
        self.now = now
        self.source = source
        reads = ActorsReads(
            refresh: refresh, now: now, waitForLimit: waitForLimit, waitForCall: waitForCall, waitForSoon: waitForSoon
        )
        shown = Masked(source == nil ? Self.notVisible : .loading(heading))
        reads.page = self
    }

    /// What the header says, by the last read, the network path as the strip read it last and what waits for the
    /// person now.
    var status: GlanceStatus {
        GlanceStatus(
            shown.current == nil ? nil : header, connectivity: connectivity, holds: holds, now: now(),
            context: wording?.context
        )
    }
}

// MARK: - What Glance and the source's side tell it

public extension GlanceActorsFeed {
    /// The button of a part was pressed: it opens, or closes if it is open or on its way to be.
    func toggle(_ part: GlanceDisclosure) {
        guard reads.isShown, case .listed = actors else { return }
        wanted = wanted == part ? nil : part
        if case let .row(row) = wanted, opened?.row != row {
            reads.readNow()
        } else {
            publish(actors, shown.edition)
        }
    }

    /// The day has new data: it is read at once while the strip shows, and not at all otherwise.
    ///
    /// It may be called as often as there is new data, whatever Glance shows. What comes behind a dropdown is read as
    /// the strip comes back, and what comes while Glance is closed as it opens. The first call after Glance began to
    /// open is the one its first read waits for, also where the strip is still to come.
    func dayHasNewData() {
        reads.dayHasNewData()
    }

    /// The day began again: the person's erase of the activity is done, or it is midnight. What Glance shows of the day
    /// goes at once, rows and header, whether the strip shows or a dropdown does, and nothing asked for before then is
    /// ever shown. While the strip shows the day is read again. Made while an erase is still to come, the call would
    /// read again what is about to go.
    func dayBeganAgain() {
        wanted = nil
        identities.endRead()
        reads.dayBeganAgain()
        onRead?()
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
        recording = notice
        wording?.recording = notice
        dayBeganAgain()
    }
}

// MARK: - What the strip tells it

extension GlanceActorsFeed {
    /// Glance opens, and its strip reads the vitals before it shows.
    func open() {
        guard source != nil || wording != nil else { return }
        reads.open()
    }

    /// The strip shows, with the network path as it reads now. It reads if it has to, and returns at once.
    func show(_ connectivity: NetworkConnectivity?) {
        if let source {
            self.source = nil
            wording = source().map {
                GlanceActorsWording(source: $0.agents, context: $0.context, recording: recording)
            }
            wording?.source.browsers.watch(self) { feed in
                feed.reads.dayHasNewData()
            }
            if wording == nil {
                shown = Masked(recording.map { .unavailable($0.line) } ?? Self.notVisible)
            }
        }
        let wasOffline = isOffline
        self.connectivity = connectivity
        reads.show(isChanged: isOffline != wasOffline)
    }

    /// A dropdown shows in the strip's place.
    func hide() {
        reads.hide()
    }

    /// Glance closed: nothing of what it showed is kept, but for the numbers of the rows, which are never given again.
    func close() {
        reads.close()
        connectivity = nil
        wanted = nil
    }

    private var isOffline: Bool {
        connectivity == .notConnected
    }
}

// MARK: - Its reads

extension GlanceActorsFeed: ActorsPage {
    func work(at moment: Date) -> (@Sendable () async -> GlanceActorsWording.Read?)? {
        guard let wording, recording?.keepsRuns != false else { return nil }
        let (row, isOffline, identities) = (wantedRow, isOffline, identities)
        return {
            await wording.read(at: moment, isOffline: isOffline, opening: row, identities: identities)
        }
    }

    func work(
        again read: GlanceActorsWording.Read,
        at moment: Date
    ) -> (@Sendable () async -> GlanceActorsWording.Read)? {
        guard let wording else { return nil }
        let (day, row, isOffline, identities) = (read.day, wantedRow, isOffline, identities)
        return {
            await wording.words(
                of: (day, read.edition), at: moment, isOffline: isOffline, opening: row, identities: identities
            )
        }
    }

    func mayChangeSoon(_ read: GlanceActorsWording.Read) -> Bool {
        read.day.goingOn.mayChangeSoon
    }

    /// Lets go of what was shown, rows and header. The part the person opened stays asked for.
    func load() {
        let fallback = recording.map { GlanceActors.unavailable($0.line) }
        shown = Masked(fallback ?? (wording == nil && source == nil ? Self.notVisible : .loading(heading)))
        header = nil
        opened = nil
    }

    func finished(_ read: GlanceActorsWording.Read) {
        identities = read.identities
        say(read)
    }

    func wordedAgain(_ read: GlanceActorsWording.Read) {
        say(read)
    }

    func gaveUp() {
        SightLog(.presentation).error("Glance's agents: a read gave nothing in time")
        header = nil
        opened = nil
        publish(.unavailable(recording?.line ?? GlanceNotice.notRead.text.text))
        onRead?()
    }

    /// The row whose places are to be read, or `nil` with none.
    private var wantedRow: AgentRow.Identity? {
        guard case let .row(row) = wanted else { return nil }
        return row
    }

    /// Shows the words of a read, its rows and its header in one turn.
    private func say(_ read: GlanceActorsWording.Read) {
        guard read.edition.isCurrent else { return }
        header = recording == nil ? read.header : nil
        opened = read.opened
        if case let .listed(list) = read.actors {
            heading = list.heading.ofNow
        }
        publish(read.actors, read.edition)
        onRead?()
    }

    /// Shows a list with the part open that was asked for, if it is there and can be.
    private func publish(_ new: GlanceActors, _ edition: BrowserSessions.Edition? = nil) {
        var next = new
        if case let .listed(list) = new {
            let open: GlanceActorList.Opened? = switch wanted {
            case .online: .online
            case let .row(row): opened.flatMap { $0.row == row ? .row(row, $0.places) : nil }
            case nil: nil
            }
            next = .listed(list.opening(open))
        }
        if next != shown.current {
            shown = Masked(next, edition)
            published += 1
        }
    }
}
