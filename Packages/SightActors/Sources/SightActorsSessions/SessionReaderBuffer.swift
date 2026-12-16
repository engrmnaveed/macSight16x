// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The session events one reader has not been given yet, and what that reader holds: the rule for a reader that falls
/// behind (`SessionSource`), as the process provider keeps it for its subscribers (architecture §16.2).
///
/// Pure. The seam appends each step's events, and the reader takes them one at a time (`next`); "delivered" means
/// taken. It holds at most `limit` events not yet delivered.
/// - **Falling behind.** When a step's events would take the buffer past its limit, everything not yet delivered is
///   discarded, never the oldest alone, so the reader is never handed a change whose `opened` was lost. From then until
///   it next asks, nothing more is kept for it.
/// - **What it is told.** When it next asks, the seam makes its resync from what it published, with the sessions the
///   reader holds going on and the moment it was last given (`SessionPublisher.resync(for:from:)`).
/// - **Again during a resync.** A reader that falls behind again before the marker voids the resync: the next gap
///   starts where the one before ended, if that one was delivered.
/// - **Bounded.** It holds at most `limit` events and the roots of the sessions the reader holds going on. Its storage
///   stays within twice the limit, delivered events included, and holds nothing once the reader has taken everything.
struct SessionReaderBuffer: Sendable {
    /// The most events held that the reader has not been given.
    let limit: Int

    private var pending: [SessionEvent] = []
    private var head = 0
    /// The sessions the reader holds going on, from the events it was given, outside a run under way.
    private(set) var held: Set<SessionRoot> = []
    /// The run being delivered (the opening, or a resync): the sessions it restated going on, and its latest moment.
    private var run: Run? = Run()
    /// The latest moment the reader was given outside a run, gap ends and a finished run's latest included.
    private var latest: Date?
    /// The moment its opening describes, where a gap starts when nothing with a moment was given before it.
    private let start: Date?
    /// Whether it has fallen behind and not asked since, and the moment the next gap starts from.
    private(set) var isBehind = false
    private var behindFrom: Date?

    /// How many times the reader has fallen behind.
    private(set) var timesFellBehind = 0

    private struct Run: Sendable {
        var restated: Set<SessionRoot> = []
        var latest: Date?
    }

    /// Makes the buffer of a reader whose stream starts with `opening`, which describes the moment `start`, and ends
    /// with the marker. A limit below three is three.
    init(opening: [SessionEvent], start: Date?, limit: Int) {
        self.limit = max(3, limit)
        self.start = start
        pending = opening
    }

    /// How many events wait to be delivered.
    var pendingCount: Int {
        pending.count - head
    }

    /// How many events the buffer stores, delivered ones not yet dropped included: what its memory holds.
    var storedCount: Int {
        pending.count
    }

    /// Whether the reader has an event to take now: one held, or the gap that starts a resync.
    var hasNext: Bool {
        pendingCount > 0 || isBehind
    }

    /// Takes in one step's events, or falls behind if they do not fit.
    mutating func append(_ events: [SessionEvent]) {
        guard !events.isEmpty, !isBehind else { return }
        guard pendingCount + events.count <= limit else {
            fallBehind(discarding: events)
            return
        }
        compact()
        pending += events
    }

    /// The next event for the reader, or `nil` when there is none yet. When it has fallen behind, `resync` makes its
    /// resync now, from the sessions it holds going on and the moment its gap starts.
    mutating func next(resync: (_ held: Set<SessionRoot>, _ from: Date?) -> [SessionEvent]) -> SessionEvent? {
        if pendingCount == 0, isBehind {
            pending = resync(held, behindFrom)
            head = 0
            isBehind = false
            behindFrom = nil
        }
        guard head < pending.count else { return nil }
        let event = pending[head]
        head += 1
        // Everything delivered: nothing is kept, so a reader that keeps up holds no storage between steps.
        if head == pending.count {
            pending.removeAll(keepingCapacity: true)
            head = 0
        }
        deliver(event)
        return event
    }
}

private extension SessionReaderBuffer {
    /// Discards everything not delivered. The next gap starts at the last moment the reader was given, or where its
    /// stream started, or else at the earliest moment it lost.
    mutating func fallBehind(discarding events: [SessionEvent]) {
        // A gap lost is lost from its start.
        let lost = (pending[head...] + events).compactMap(\.earliestMoment).min()
        pending = []
        head = 0
        isBehind = true
        behindFrom = latest ?? start ?? lost
        timesFellBehind += 1
    }

    /// Notes what the reader now knows from an event it was given.
    mutating func deliver(_ event: SessionEvent) {
        switch event {
        case let .gap(gap):
            advance(to: gap.to)
            if gap.reason.startsResync {
                run = Run()
            }
        case .resynchronized:
            finishRun()
        case let .opened(session, moment):
            opened(session, at: moment)
        case let .changed(_, moment), let .notObserving(moment):
            advance(to: moment)
        case let .ended(session, moment):
            if run == nil {
                held.remove(session.root)
                advance(to: moment)
            } else {
                carry(moment)
            }
        }
    }

    /// A session the reader now holds going on, unless its life is over: in a run, once the run's marker comes.
    mutating func opened(_ session: AgentSession, at moment: Date) {
        if run != nil {
            if !session.life.isEnded {
                run?.restated.insert(session.root)
            }
            carry(moment)
        } else {
            if !session.life.isEnded {
                held.insert(session.root)
            }
            advance(to: moment)
        }
    }

    /// The marker: what the run restated going on is what the reader holds.
    mutating func finishRun() {
        if let finished = run {
            held = finished.restated
            if let carried = finished.latest {
                advance(to: carried)
            }
        }
        run = nil
    }

    /// Notes a moment a run carried: what follows its marker is no earlier.
    mutating func carry(_ moment: Date) {
        if run?.latest.map({ moment > $0 }) ?? true {
            run?.latest = moment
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
