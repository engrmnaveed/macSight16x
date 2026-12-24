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
/// **When it reads.** `GlanceFeed` tells it at each build of the strip that the strip shows (`show(_:)`), with the
/// network path as its header has it. It reads when there is nothing to show yet, and at once when the Mac goes offline
/// or comes back. While the strip stays it reads again by one clock (`Refresh`): its own minute, or the one that brings
/// new data, where it is told of that (`dayHasNewData()`). A feed that is told waits for that call at an opening too,
/// for a second at most (`GlanceFirstRead`).
///
/// **What it keeps.** While a dropdown shows it reads nothing and keeps what it had (`hide()`). What is a minute old by
/// the time the strip is back is not shown again: rows and header load, as at an opening. Closed, it lets go of all of
/// it (`close()`), so that Glance never opens on what was so an hour ago.
///
/// **What it says of now.** Where it is told of new data and nothing newer was read for three minutes
/// (`longestShown`), what stands there is worded again as a day read too short a way: no agent is talking, working or
/// connected then, none is counted, and a line says how far the connections were read.
///
/// **What it publishes.** Each read runs off the main actor (`GlanceActorsWording`), and only the last one asked for is
/// published. A read has `AgentsFeed.readLimit` to answer in, and then Glance says that the connections could not be
/// read, until the next one.
///
/// **The part that is open** is one at most. A row's places are read only for the row that is opened, so the row opens
/// once they are there; the line for what else is online opens at once.
@MainActor
@Observable
public final class GlanceActorsFeed {
    /// How long after a read was asked for the next one is, in seconds, on the feed's own clock; and how old what was
    /// shown may be as the strip comes back.
    static let interval: TimeInterval = 60

    /// How long what was read is said to be so now, in seconds, by a feed that reads only when it is told. It is longer
    /// than any read takes that a call each minute asks for, so it passes only where the calls stopped, or no read of
    /// them is answered.
    static let longestShown: TimeInterval = 3 * 60

    /// What stands under the strip.
    public private(set) var actors: GlanceActors

    /// Told that a read was published, in the same turn, so that the header never says less or more than the rows.
    @ObservationIgnored var onRead: (() -> Void)?

    /// What waits for the person now, or `nil` for nothing. The header says it before anything else.
    @ObservationIgnored var holds: StatusFacts.Holds?

    /// Where the day is read from and what its words are made with, or `nil` in a build that reads no connections. It
    /// is asked for once, when the strip first shows, so that nothing is read of a day nobody looks at.
    @ObservationIgnored private var source: (@MainActor () -> Source?)?
    @ObservationIgnored private var wording: GlanceActorsWording?
    @ObservationIgnored private let refresh: Refresh
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let waitForLimit: @Sendable () async -> Void
    @ObservationIgnored let firstRead: GlanceFirstRead

    /// The heading of the kind of day that was read last, which the rows that load have too.
    @ObservationIgnored private var heading: GlanceActorsHeading

    // Of the read published last.
    @ObservationIgnored private var header: GlanceActorsHeader?
    @ObservationIgnored private var identities = AgentsIdentities()
    @ObservationIgnored private var opened: GlanceActorsWording.Opened?
    /// The moment that what is shown is of, or `nil` while it loads.
    @ObservationIgnored private var shownMoment: Date?
    /// The day that what is shown was worded from, until it is worded again as one too old, or `nil` with none.
    @ObservationIgnored private var shownDay: AgentsReading?
    @ObservationIgnored private(set) var wordingAgain: Task<Void, Never>?

    @ObservationIgnored private var isShown = false
    /// The network path as the strip read it last.
    @ObservationIgnored private var connectivity: NetworkConnectivity?
    /// The part the person asked for, which opens once it can.
    @ObservationIgnored private var wanted: GlanceDisclosure?
    /// When the last read was asked for, or `nil` when there is none, when it was dropped before it answered, or when
    /// new data came after it that nothing has read.
    @ObservationIgnored private var asked: Date?
    /// Whether new data came while a read was out, so that another has to follow it.
    @ObservationIgnored private var hasNewer = false
    /// The number of the last read asked for, or a later one once it was dropped: a read with another is stale.
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private(set) var reading: Task<Void, Never>?
    @ObservationIgnored private(set) var limit: Task<Void, Never>?

    /// How many reads were asked for and how many values were published: for tests and measurement.
    @ObservationIgnored private(set) var started = 0
    @ObservationIgnored private(set) var published = 0

    /// Makes a feed that reads nothing until the strip shows.
    ///
    /// - Parameters:
    ///   - isOfLooks: Whether the source only looks at connections now and then (`ListedDay.isOfLooks`), for the
    ///     heading over what loads. Every read says so itself. It has no default: with it left out, such a day would
    ///     load under "Active now".
    ///   - refresh: What makes it read again while the strip stays. It has no default either: with it left out, a
    ///     source that tells of new data would be read by two clocks.
    ///   - now: The source's clock: the demo clock in demo mode.
    ///   - source: Where the day is read, or `nil` where it cannot be: Glance then says that connections aren't
    ///     visible.
    public convenience init(
        isOfLooks: Bool,
        refresh: Refresh,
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

    /// The same, with what the wait for a read's limit is, and the first read's for a call: a test passes ones it ends
    /// itself.
    init(
        isOfLooks: Bool,
        refresh: Refresh,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void,
        waitForCall: @escaping @Sendable () async -> Void = GlanceFirstRead.waitForLimit,
        source: (@MainActor () -> Source?)?
    ) {
        let heading: GlanceActorsHeading = isOfLooks ? .runningNow : .activeNow
        self.heading = heading
        self.refresh = refresh
        self.now = now
        self.waitForLimit = waitForLimit
        firstRead = GlanceFirstRead(waitForLimit: waitForCall)
        self.source = source
        actors = source == nil ? Self.notVisible : .loading(heading)
    }

    /// What the header says, by the last read, the network path as the strip read it last and what waits for the
    /// person now.
    var status: GlanceStatus {
        GlanceStatus(header, connectivity: connectivity, holds: holds, now: now(), context: wording?.context)
    }
}

// MARK: - What Glance tells it

public extension GlanceActorsFeed {
    /// The button of a part was pressed: it opens, or closes if it is open or on its way to be.
    func toggle(_ part: GlanceDisclosure) {
        guard isShown, case .listed = actors else { return }
        wanted = wanted == part ? nil : part
        if case let .row(row) = wanted, opened?.row != row {
            read(at: now())
        } else {
            publish(actors)
        }
    }
}

// MARK: - What the source's side tells it

public extension GlanceActorsFeed {
    /// The day has new data: it is read at once while the strip shows, and not at all otherwise.
    ///
    /// It may be called as often as there is new data, whatever Glance shows. A read that is out is let finish, since
    /// one that takes longer than the time between two calls would never be shown, and one more follows it. What comes
    /// behind a dropdown is read as the strip comes back, and what comes while Glance is closed as it opens.
    ///
    /// The first call after Glance began to open is the one its first read waits for, also where the strip is still to
    /// come.
    func dayHasNewData() {
        if firstRead.isAwaited {
            firstRead.end()
            readFirst()
            return
        }
        guard wording != nil else { return }
        if !isShown {
            asked = nil
        } else if isReading {
            hasNewer = true
        } else {
            read(at: now())
        }
    }
}

// MARK: - What the strip tells it

extension GlanceActorsFeed {
    /// Glance opens, and its strip reads the vitals before it shows. The first read of a feed that is told of new data
    /// waits from here on for that call. A feed with a minute of its own reads as the strip shows.
    func open() {
        guard refresh == .whenTold, source != nil || wording != nil else { return }
        firstRead.begin { [weak self] in self?.readFirst() }
    }

    /// The strip shows, with the network path as it reads now. It reads if it has to, and returns at once.
    func show(_ connectivity: NetworkConnectivity?) {
        if let source {
            self.source = nil
            wording = source().map { GlanceActorsWording(source: $0.agents, context: $0.context) }
            if wording == nil {
                actors = Self.notVisible
            }
        }
        let wasOffline = isOffline
        let isBack = !isShown
        self.connectivity = connectivity
        isShown = true
        // While the first read waits, the path is only noted: the Mac being offline is no reason to read before it.
        guard wording != nil, !firstRead.isAwaited else { return }
        let moment = now()
        if let shownMoment {
            if isBack, Self.isPast(shownMoment, by: Self.interval, at: moment) {
                load()
            } else if refresh == .whenTold, Self.isPast(shownMoment, by: Self.longestShown, at: moment) {
                wordAgain(asOf: max(moment, shownMoment.addingTimeInterval(Self.longestShown)))
            }
        }
        let isPast = asked.map {
            Self.isPast($0, by: Self.interval, at: moment) && (isBack || refresh == .everyMinute)
        } ?? true
        if isPast || isOffline != wasOffline {
            read(at: moment)
        }
    }

    /// Whether so many seconds have passed since an earlier moment, or the clock was set back by as much.
    private static func isPast(_ earlier: Date, by seconds: TimeInterval, at moment: Date) -> Bool {
        abs(moment.timeIntervalSince(earlier)) >= seconds
    }

    /// Lets go of what was shown, rows and header, which then load. The part the person opened stays asked for.
    private func load() {
        actors = .loading(heading)
        header = nil
        opened = nil
        shownMoment = nil
        letGoOfDay()
    }

    /// A dropdown shows in the strip's place: whatever is being read is dropped, to be read again when the strip is
    /// back, and what was shown is kept for a minute from when it was so.
    func hide() {
        isShown = false
        if isReading {
            asked = nil
        }
        drop()
    }

    /// Glance closed: nothing of what it showed is kept, but for the numbers of the rows, which are never given again.
    func close() {
        firstRead.end()
        hide()
        connectivity = nil
        guard wording != nil else { return }
        load()
        wanted = nil
        asked = nil
    }

    private var isOffline: Bool {
        connectivity == .notConnected
    }
}

// MARK: - Reads

private extension GlanceActorsFeed {
    /// Makes whatever is being read stale and tells its source to stop. It never waits for it.
    func drop() {
        latest += 1
        isReading = false
        hasNewer = false
        reading?.cancel()
        limit?.cancel()
    }

    /// The first read of an opening waits no longer. With the strip still to come, `show(_:)` reads.
    func readFirst() {
        guard isShown, asked == nil else { return }
        read(at: now())
    }

    /// The row whose places are to be read, or `nil` with none.
    var wantedRow: AgentRow.Identity? {
        guard case let .row(row) = wanted else { return nil }
        return row
    }

    func read(at moment: Date) {
        guard let wording else { return }
        drop()
        asked = moment
        isReading = true
        started += 1
        let request = latest
        let (row, isOffline, identities, waitForLimit) = (wantedRow, isOffline, identities, waitForLimit)
        reading = Task { [weak self] in
            let result = await wording.read(at: moment, isOffline: isOffline, opening: row, identities: identities)
            self?.finish(result, request: request)
        }
        limit = Task { [weak self] in
            await waitForLimit()
            guard !Task.isCancelled else { return }
            self?.giveUp(request)
        }
    }

    /// Publishes a read that is still the last one asked for, and keeps of it what the next one goes on from.
    func finish(_ result: GlanceActorsWording.Read, request: Int) {
        guard request == latest else { return }
        isReading = false
        limit?.cancel()
        letGoOfDay()
        identities = result.identities
        shownMoment = asked
        shownDay = result.day
        say(result)
        if hasNewer {
            read(at: now())
        }
    }

    /// Shows the words of a read, its rows and its header in one turn.
    func say(_ result: GlanceActorsWording.Read) {
        header = result.header
        opened = result.opened
        if case let .listed(list) = result.actors {
            heading = list.heading.ofNow
        }
        publish(result.actors)
        onRead?()
    }

    /// What is shown is too old to be said of now. Its day is worded once more, as of a moment by which it counts as
    /// read too short a way. That reads nothing, and a read that is out goes on: what it gives takes the place of this.
    func wordAgain(asOf moment: Date) {
        guard let wording, let day = shownDay else { return }
        letGoOfDay()
        let (row, isOffline, identities) = (wantedRow, isOffline, identities)
        wordingAgain = Task { [weak self] in
            // The numbers of its agents are the ones they have, so what it gives of them is not kept.
            let result = await wording.words(
                of: day, at: moment, isOffline: isOffline, opening: row, identities: identities
            )
            guard !Task.isCancelled else { return }
            self?.say(result)
        }
    }

    /// Lets go of the day that what is shown was worded from, so that it is not worded again.
    func letGoOfDay() {
        shownDay = nil
        wordingAgain?.cancel()
    }

    /// Drops a read that is still out when its limit has passed, and says that the connections could not be read.
    func giveUp(_ request: Int) {
        guard request == latest else { return }
        let readsAgain = hasNewer
        drop()
        letGoOfDay()
        SightLog(.presentation).error("Glance's agents: a read did not answer in time and was dropped")
        header = nil
        opened = nil
        shownMoment = asked
        publish(.unavailable(GlanceNotice.notRead.text.text))
        onRead?()
        if readsAgain {
            read(at: now())
        }
    }

    /// Shows a list with the part open that was asked for, if it is there and can be.
    func publish(_ new: GlanceActors) {
        var next = new
        if case let .listed(list) = new {
            let open: GlanceActorList.Opened? = switch wanted {
            case .online: .online
            case let .row(row): opened.flatMap { $0.row == row ? .row(row, $0.places) : nil }
            case nil: nil
            }
            next = .listed(list.opening(open))
        }
        if next != actors {
            actors = next
            published += 1
        }
    }
}
