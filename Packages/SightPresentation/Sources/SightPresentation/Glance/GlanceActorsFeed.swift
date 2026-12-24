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
/// network path as its header has it. It reads when there is nothing to show yet, a minute after the last read was
/// asked for, and at once when the Mac goes offline or comes back. While a dropdown shows it reads nothing and keeps
/// what it had (`hide()`); closed, it lets go of all of it (`close()`), so that Glance never opens on what was so an
/// hour ago.
///
/// **What it publishes.** Each read runs off the main actor (`GlanceActorsWording`), and only the last one asked for is
/// published. A read has `AgentsFeed.readLimit` to answer in, and then Glance says that the connections could not be
/// read, until the next one a minute later.
///
/// **The part that is open** is one at most. A row's places are read only for the row that is opened, so the row opens
/// once they are there; the line for what else is online opens at once.
@MainActor
@Observable
public final class GlanceActorsFeed {
    /// How long after a read was asked for the next one is, in seconds.
    static let interval: TimeInterval = 60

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
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let waitForLimit: @Sendable () async -> Void

    /// The heading the rows had last, which the ones that load have too.
    @ObservationIgnored private var heading: GlanceActorsHeading

    // Of the read published last.
    @ObservationIgnored private var header: GlanceActorsHeader?
    @ObservationIgnored private var identities = AgentsIdentities()
    @ObservationIgnored private var opened: GlanceActorsWording.Opened?

    @ObservationIgnored private var isShown = false
    /// The network path as the strip read it last.
    @ObservationIgnored private var connectivity: NetworkConnectivity?
    /// The part the person asked for, which opens once it can.
    @ObservationIgnored private var wanted: GlanceDisclosure?
    /// When the last read was asked for, or `nil` when there is none, or when it was dropped before it answered.
    @ObservationIgnored private var asked: Date?
    /// The number of the last read asked for, or a later one once it was dropped: a read with another is stale.
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var isReading = false
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?

    /// How many reads were asked for and how many values were published: for tests and measurement.
    @ObservationIgnored private(set) var started = 0
    @ObservationIgnored private(set) var published = 0

    /// Where a day is read from, and what its words are made with.
    public struct Source {
        let agents: AgentsSource
        let context: SentenceContext

        /// Pairs a source with the context of its words, whose reserved names come from the registry the source named
        /// its agents by.
        public init(_ agents: AgentsSource, context: SentenceContext) {
            self.agents = agents
            self.context = context
        }
    }

    /// Makes a feed that reads nothing until the strip shows.
    ///
    /// - Parameters:
    ///   - isOfLooks: Whether the source only looks at connections now and then (`ListedDay.isOfLooks`), for the
    ///     heading over what loads. Every read says so itself. It has no default: with it left out, such a day would
    ///     load under "Active now".
    ///   - now: The source's clock: the demo clock in demo mode.
    ///   - source: Where the day is read, or `nil` where it cannot be: Glance then says that connections aren't
    ///     visible.
    public convenience init(
        isOfLooks: Bool,
        now: @escaping @Sendable () -> Date,
        source: @escaping @MainActor () -> Source?
    ) {
        self.init(isOfLooks: isOfLooks, now: now, waitForLimit: AgentsFeed.waitForReadLimit, source: source)
    }

    /// The same, with what the wait for a read's limit is: a test passes one it ends itself.
    init(
        isOfLooks: Bool,
        now: @escaping @Sendable () -> Date,
        waitForLimit: @escaping @Sendable () async -> Void,
        source: (@MainActor () -> Source?)?
    ) {
        let heading: GlanceActorsHeading = isOfLooks ? .runningNow : .activeNow
        self.heading = heading
        self.now = now
        self.waitForLimit = waitForLimit
        self.source = source
        actors = source == nil ? Self.notVisible : .loading(heading)
    }

    /// A feed of a build that reads no connections: "Connections aren't visible yet.", and a header of the vitals
    /// alone.
    public static func unavailable() -> GlanceActorsFeed {
        // It never loads, so the kind of day does not matter.
        GlanceActorsFeed(isOfLooks: false, now: { .now }, waitForLimit: AgentsFeed.waitForReadLimit, source: nil)
    }

    private static var notVisible: GlanceActors {
        .unavailable(GlanceNotice.notVisibleYet.text.text)
    }

    /// What the header says, by the last read, the network path as the strip read it last and what waits for the
    /// person now.
    var status: GlanceStatus {
        GlanceStatus(header, connectivity: connectivity, holds: holds, now: now(), context: wording?.context)
    }

    /// Returns once the last read asked for has finished or been dropped. For tests.
    func settle() async {
        await reading?.value
    }

    /// Returns once the limit of the last read asked for has passed and been acted on, or was called off. For tests.
    func settleLimit() async {
        await limit?.value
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

extension GlanceActorsFeed {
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
        self.connectivity = connectivity
        isShown = true
        guard wording != nil else { return }
        let moment = now()
        let isDue = asked.map { abs(moment.timeIntervalSince($0)) >= Self.interval } ?? true
        if isDue || isOffline != wasOffline {
            read(at: moment)
        }
    }

    /// A dropdown shows in the strip's place: whatever is being read is dropped, to be read again when the strip is
    /// back, and what was shown is kept.
    func hide() {
        isShown = false
        if isReading {
            asked = nil
        }
        drop()
    }

    /// Glance closed: nothing of what it showed is kept, but for the numbers of the rows, which are never given again.
    func close() {
        hide()
        connectivity = nil
        guard wording != nil else { return }
        actors = .loading(heading)
        header = nil
        opened = nil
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
        reading?.cancel()
        limit?.cancel()
    }

    func read(at moment: Date) {
        guard let wording else { return }
        drop()
        asked = moment
        isReading = true
        started += 1
        let request = latest
        var row: AgentRow.Identity?
        if case let .row(asked) = wanted {
            row = asked
        }
        let (isOffline, identities, waitForLimit) = (isOffline, identities, waitForLimit)
        reading = Task { [weak self, row] in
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
        identities = result.identities
        header = result.header
        opened = result.opened
        if case let .listed(list) = result.actors {
            heading = list.heading
        }
        publish(result.actors)
        onRead?()
    }

    /// Drops a read that is still out when its limit has passed, and says that the connections could not be read.
    func giveUp(_ request: Int) {
        guard request == latest else { return }
        drop()
        SightLog(.presentation).error("Glance's agents: a read did not answer in time and was dropped")
        header = nil
        opened = nil
        publish(.unavailable(GlanceNotice.notRead.text.text))
        onRead?()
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
