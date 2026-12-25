// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The events one subscriber has not been given yet, held by the provider, and what that subscriber knows: the
/// stream contract's rule for a subscriber that falls behind (architecture §16.2).
///
/// Pure. The provider appends each look's events, and the subscriber takes them one at a time (`next`); "delivered"
/// means taken. The buffer holds at most `limit` events not yet delivered, `ProviderStream.bufferLimit` for a real
/// stream: one resync, the provider's open-record limit and the gap and marker that bracket it, always fits.
/// - **Falling behind.** When a look's events would take the buffer past its limit, everything not yet delivered is
///   discarded, never the oldest alone, so the subscriber is never handed an update whose report was lost. From then
///   until it next asks, nothing more is kept for it but the final records of what it holds open.
/// - **What it is told.** When it next asks, it is given, in this order: a gap with the reason
///   `subscriberFellBehind`, from the moment of the last event it was given (or the moment its stream started) to the
///   moment the resync describes, the latest completed look; the resync: every record open now, as it stands, and the
///   final record of each it held open that closed in the lost span, while the records stay within `limit - 2` less
///   what closes the run and what follows it; for connections, the latest look (`lookedAt`) last; then the
///   `resynchronized` marker; and for processes, right after it, that the first pass is over, if it is
///   (`firstPassEnded`). What it held open that the resync neither reports nor ends ended inside the gap.
/// - **Again during a resync.** A subscriber that falls behind again before the marker voids the resync: a new gap,
///   from the end of the one before (from the moment it had before the resync's gap, if that gap was not delivered
///   either), and a new resync from the beginning.
/// - **Bounded.** It holds at most `limit` events, the identifiers of what the subscriber holds open (no more than the
///   stream has open), and final records of those. Its storage stays within twice the limit, delivered events
///   included, and holds nothing once the subscriber has taken everything.
public struct SubscriberBuffer<Event: StreamEvent>: Sendable {
    /// The most events held that the subscriber has not been given.
    public let limit: Int

    /// The events not yet delivered, from `head` on.
    private var pending: [Event] = []
    private var head = 0
    /// For each record an event not yet delivered closes, how many such events there are: kept as events come and go,
    /// so the ends held are known without reading the events that wait.
    private var pendingEnds: [Event.RecordID: Int] = [:]

    /// The records the subscriber holds open, from the events it was given, outside a run under way.
    private var held: Set<Event.RecordID> = []
    /// The run being delivered (the opening, or a resync): what it reported open, and the latest moment it carried.
    private var run: Run?
    /// The latest moment the subscriber was given outside a run, gap ends and a finished run's latest included.
    private var latest: Date?
    /// The moment the stream's opening describes, where a gap starts when nothing was given before it.
    private let start: Date
    /// When it fell behind, the moment the next gap starts from; `nil` while it keeps up.
    private var behindFrom: Date?
    /// The final records of what it holds open that closed while they could not be given to it.
    private var finals: [Event.RecordID: Event] = [:]

    /// How many times the subscriber has fallen behind.
    public private(set) var timesFellBehind = 0

    private struct Run: Sendable {
        var reported: Set<Event.RecordID> = []
        var latest: Date?
    }

    /// Makes the buffer of a subscriber whose stream starts with `opening`, which describes the moment `start`: a run
    /// ended by the marker, and what is restated after it. A limit below three is three.
    public init(opening: [Event], start: Date, limit: Int) {
        self.limit = max(3, limit)
        self.start = start
        run = Run()
        append(opening)
    }

    /// How many events wait to be delivered.
    public var pendingCount: Int {
        pending.count - head
    }

    /// How many records the buffer counts the subscriber as holding open, outside a run under way.
    var heldCount: Int {
        held.count
    }

    /// How many events the buffer stores, delivered ones not yet dropped included: what its memory holds.
    var storedCount: Int {
        pending.count
    }

    /// Whether the subscriber has fallen behind and not yet asked since.
    public var isBehind: Bool {
        behindFrom != nil
    }

    /// Whether the subscriber has an event to take now: one held, or the gap that starts a resync.
    public var hasNext: Bool {
        pendingCount > 0 || isBehind
    }

    /// The records whose end the buffer holds for its subscriber and has not delivered: in the events waiting, or
    /// kept while it is behind. A resync puts their ends in order with what is open, so whoever keeps their records
    /// keeps them, and the chain of parents above them, until they are delivered (`SamplingCore`). Kept as events
    /// come and go: its cost is the number of ends held, never the number of events waiting.
    public var endsHeld: Set<Event.RecordID> {
        Set(finals.keys).union(pendingEnds.keys)
    }

    /// Takes in one look's events, or falls behind if they do not fit.
    public mutating func append(_ events: [Event]) {
        guard !events.isEmpty else { return }
        if isBehind {
            harvest(events[...])
            return
        }
        guard pendingCount + events.count <= limit else {
            fallBehind(adding: events)
            return
        }
        compact()
        pending += events
        noteEnds(of: events[...])
    }

    /// The next event for the subscriber, or `nil` when there is none yet.
    ///
    /// When it has fallen behind, the resync is made now: `moment` is the moment it describes, the latest completed
    /// look; `openNow` gives every record open now, each as an `appeared` event; `order` puts the resync's events,
    /// open records and final records together, in the order the stream's contract asks for; `closingRun` gives what
    /// the run restates last, before its marker (for connections, the latest look); and `afterRun` what is restated
    /// right after the marker (for processes, that the first pass is over).
    public mutating func next(
        moment: Date,
        openNow: () -> [Event],
        order: ([Event]) -> [Event],
        closingRun: () -> [Event] = { [] },
        afterRun: () -> [Event] = { [] }
    ) -> Event? {
        if pendingCount == 0, let from = behindFrom {
            let (closing, after) = (closingRun(), afterRun())
            let others = closing.count + after.count
            pending = resync(from: from, moment: moment, open: openNow(), leaving: others, order: order)
            pending += closing + [Event.marker] + after
            head = 0
            behindFrom = nil
            pendingEnds = [:]
            noteEnds(of: pending[...])
        }
        guard head < pending.count else { return nil }
        let event = pending[head]
        head += 1
        if let closed = event.closedRecord {
            let left = (pendingEnds[closed] ?? 1) - 1
            pendingEnds[closed] = left > 0 ? left : nil
        }
        // Everything delivered: nothing is kept, so a subscriber that keeps up holds no storage between looks.
        if head == pending.count {
            pending.removeAll(keepingCapacity: true)
            head = 0
        }
        deliver(event)
        return event
    }
}

private extension SubscriberBuffer {
    /// Discards everything not delivered, keeping the final records of what the subscriber holds open.
    mutating func fallBehind(adding events: [Event]) {
        harvest(pending[head...])
        harvest(events[...])
        pending = []
        head = 0
        pendingEnds = [:]
        behindFrom = latest ?? start
        timesFellBehind += 1
    }

    /// Counts the records these events, now waiting, close.
    mutating func noteEnds(of events: ArraySlice<Event>) {
        for event in events {
            if let closed = event.closedRecord {
                pendingEnds[closed, default: 0] += 1
            }
        }
    }

    /// Keeps the final record of each event that closes a record the subscriber holds open.
    mutating func harvest(_ events: ArraySlice<Event>) {
        for event in events {
            if let closed = event.closedRecord, held.contains(closed) {
                finals[closed] = event
            }
        }
    }

    /// The gap and the resync's records: every record open now, and final records while they fit with the gap, the
    /// marker and the `others` the resync carries.
    func resync(
        from: Date, moment: Date, open: [Event], leaving others: Int, order: ([Event]) -> [Event]
    ) -> [Event] {
        let openIDs = Set(open.compactMap(\.openedRecord))
        let room = max(0, limit - 2 - others - open.count)
        let closed = finals.values
            .filter { $0.closedRecord.map { !openIDs.contains($0) } ?? false }
            .sorted { ($0.reportedMoment ?? .distantPast) < ($1.reportedMoment ?? .distantPast) }
            .prefix(room)
        let gap = ObservationGap(from: from, to: max(from, moment), reason: .subscriberFellBehind)
        return (gap.map { [Event.gap($0)] } ?? []) + order(open + closed)
    }

    /// Notes what the subscriber now knows from an event it was given.
    mutating func deliver(_ event: Event) {
        if let gap = event.reportedGap {
            advance(to: gap.to)
            if gap.reason.startsResync {
                run = Run()
            }
            return
        }
        if event.isMarker {
            if let carried = run?.latest {
                advance(to: carried)
            }
            held = run?.reported ?? held
            run = nil
            finals = [:]
            return
        }
        if var current = run {
            if let opened = event.openedRecord {
                current.reported.insert(opened)
            }
            if let moment = event.reportedMoment, current.latest.map({ moment > $0 }) ?? true {
                current.latest = moment
            }
            run = current
            return
        }
        if let opened = event.openedRecord {
            held.insert(opened)
        }
        if let closed = event.closedRecord {
            held.remove(closed)
        }
        if let moment = event.reportedMoment {
            advance(to: moment)
        }
    }

    mutating func advance(to moment: Date) {
        if latest.map({ moment > $0 }) ?? true {
            latest = moment
        }
    }

    /// Drops what was delivered once it is at least half the storage, so the storage stays within twice the limit.
    mutating func compact() {
        if head > 0, head * 2 >= pending.count {
            pending.removeFirst(head)
            head = 0
        }
    }
}
