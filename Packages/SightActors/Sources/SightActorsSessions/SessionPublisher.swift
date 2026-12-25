// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What the seam has told its readers, and the events that tell them what changed since (`SessionSource`).
///
/// Pure. It compares the engine's sessions with what it published, and gives one event for each session that changed:
/// `opened` for one the readers did not hold, `changed` when a fact other than time changed, `ended` once. It never
/// makes a value: each event carries the engine's own record. An ended session the engine keeps is followed silently,
/// so that an opening and a snapshot show it as it stands, but nothing more is sent for it.
struct SessionPublisher: Sendable {
    /// Every session the engine keeps, as the readers were last told; an ended one as the engine has it now.
    private(set) var published: [SessionRoot: AgentSession] = [:]
    /// The engine's sessions at the last step, so that a step that changed none costs a comparison of one storage.
    private var lastCompared: [SessionRoot: AgentSession] = [:]
    /// The latest moment published: of a session event, or a gap's end.
    private(set) var latest: Date?
    /// The latest moment the engine's sessions were compared at, whether or not one had changed, or `nil` before the
    /// first opening was read. Never before `latest`.
    private(set) var observedThrough: Date?
    /// How many times what is published changed.
    private(set) var changeCount: Int
    /// How many times the engine let go of a session going on before its end could be published.
    private(set) var endsNotReported = 0
    /// The last moment observed, while observing has stopped; `nil` while observing.
    private(set) var notObservedSince: Date?
    /// Whether what is published holds every agent the first pass over the signatures found, by the registry file and
    /// the answers in use: that the pass is over, and no change of those waits to be settled.
    private(set) var isFirstPassOver = false

    /// Makes one that has told nothing yet, and counts its changes on from `changeCount`.
    init(changeCount: Int = 0) {
        self.changeCount = changeCount
    }

    /// Every session published, an outer one before every session inside it.
    var sessions: [AgentSession] {
        SessionOrder.outerFirst(published.values)
    }

    /// The events that bring the readers from what was published to the engine's `sessions`, all at `moment`, the
    /// latest moment the engine had, after `resumed`, the gap that ends a time of not observing, if there is one.
    ///
    /// When the engine let go of a session going on, which it does only once the session has ended, its end could not
    /// be published: the readers are then given a gap with the reason `subscriberFellBehind` from the last moment
    /// published, or from the start of `resumed`, which it then covers, and a resync, which shows that session ended
    /// inside the gap.
    mutating func step(
        _ sessions: [SessionRoot: AgentSession],
        at moment: Date?,
        after resumed: ObservationGap? = nil
    ) -> [SessionEvent] {
        var before: [SessionEvent] = []
        if let moment {
            observe(through: moment)
        }
        guard let moment, sessions != lastCompared else {
            if let resumed {
                before = pass(resumed)
            }
            return before
        }
        lastCompared = sessions
        let lost = published.contains { root, session in !session.life.isEnded && sessions[root] == nil }
        if lost {
            endsNotReported += 1
            let from = min(resumed?.from ?? latest ?? moment, moment)
            guard let gap = ObservationGap(from: from, to: moment, reason: .subscriberFellBehind) else { return [] }
            return resync(sessions, after: [gap])
        }
        if let resumed {
            before = pass(resumed)
        }
        return before + changes(to: sessions, at: moment)
    }

    /// One event for each session that changed, in order, outer sessions first.
    private mutating func changes(to sessions: [SessionRoot: AgentSession], at moment: Date) -> [SessionEvent] {
        var changed: [SessionRoot: SessionEvent] = [:]
        for (root, session) in sessions {
            let previous = published[root]
            published[root] = session
            if previous != session {
                changeCount += 1
            }
            changed[root] = Self.event(for: session, after: previous, at: moment)
        }
        for root in published.keys where sessions[root] == nil {
            published[root] = nil
            changeCount += 1
        }
        guard !changed.isEmpty else { return [] }
        advance(to: moment)
        return SessionOrder.outerFirst(changed.values.compactMap(\.session)).compactMap { changed[$0.root] }
    }

    /// A resync of the engine's `sessions` for every reader, after `gaps`, the last of which ends at the moment it
    /// describes: `opened` for each going on, which restates one the readers held, and for each the readers never
    /// held, ended or not; `ended` for each the readers held going on that has ended; then the marker. A session the
    /// readers held going on that the engine no longer keeps is left out: it ended inside the gap.
    mutating func resync(_ sessions: [SessionRoot: AgentSession], after gaps: [ObservationGap]) -> [SessionEvent] {
        guard let moment = gaps.last?.to else { return [] }
        var events = gaps.map(SessionEvent.gap)
        for session in SessionOrder.outerFirst(sessions.values) {
            switch published[session.root] {
            case nil:
                events.append(.opened(session, at: moment))
            case let previous? where !previous.life.isEnded:
                events.append(session.life.isEnded ? .ended(session, at: moment) : .opened(session, at: moment))
            case .some:
                break
            }
        }
        events.append(.resynchronized)
        published = sessions
        lastCompared = sessions
        changeCount += 1
        notObservedSince = nil
        advance(to: moment)
        return events
    }

    /// A gap passed on as it came: the provider's own, or the one the owner states when observing resumes, which ends
    /// a time of not observing.
    mutating func pass(_ gap: ObservationGap) -> [SessionEvent] {
        advance(to: gap.to)
        if notObservedSince != nil {
            notObservedSince = nil
            changeCount += 1
        }
        return [.gap(gap)]
    }

    /// That observing has stopped, since the last moment observed: once, until a gap says it resumed.
    mutating func stopObserving(since: Date) -> [SessionEvent] {
        guard notObservedSince == nil else { return [] }
        notObservedSince = since
        changeCount += 1
        advance(to: since)
        return [.notObserving(since: since)]
    }

    /// Notes whether the first pass over the signatures is over, with the sessions published as of now. A change of it
    /// is one of the snapshot, and no event: it says nothing of any session.
    mutating func noteFirstPass(isOver: Bool) {
        guard isOver != isFirstPassOver else { return }
        isFirstPassOver = isOver
        changeCount += 1
    }

    /// The opening of a new reader: every session published, as it stands, then the marker, and whether observing has
    /// stopped.
    func opening() -> [SessionEvent] {
        guard let moment = latest else { return [.resynchronized] }
        return sessions.map { .opened($0, at: moment) } + [.resynchronized] + stopped
    }

    /// The news that observing has stopped, while it has.
    private var stopped: [SessionEvent] {
        notObservedSince.map { [.notObserving(since: $0)] } ?? []
    }

    /// The resync of one reader that fell behind, which holds `held` going on and was last given the moment `from`:
    /// the gap from then to the latest moment published, every session going on, the final record of each it held
    /// that has ended and is still published, the marker, and whether observing has stopped. One it held that is no
    /// longer published ended inside the gap; one that began and ended while it was behind is left out.
    func resync(for held: Set<SessionRoot>, from: Date?) -> [SessionEvent] {
        guard let moment = latest,
              let gap = ObservationGap(from: min(from ?? moment, moment), to: moment, reason: .subscriberFellBehind)
        else { return [] }
        var events: [SessionEvent] = [.gap(gap)]
        for session in sessions {
            if held.contains(session.root) {
                events.append(session.life.isEnded ? .ended(session, at: moment) : .opened(session, at: moment))
            } else if !session.life.isEnded {
                events.append(.opened(session, at: moment))
            }
        }
        events.append(.resynchronized)
        return events + stopped
    }

    /// The event that tells readers of `session` what they were last told as `previous`, or `nil`: `opened` for one
    /// they
    /// did not hold, nothing for one whose life they were told is over, `ended` once, `changed` when a fact changed.
    private static func event(for session: AgentSession, after previous: AgentSession?, at moment: Date)
        -> SessionEvent?
    {
        guard let previous else { return .opened(session, at: moment) }
        if previous.life.isEnded {
            return nil
        }
        if session.life.isEnded {
            return .ended(session, at: moment)
        }
        return session != previous ? .changed(session, at: moment) : nil
    }

    private mutating func advance(to moment: Date) {
        if latest.map({ moment > $0 }) ?? true {
            latest = moment
        }
        observe(through: moment)
    }

    private mutating func observe(through moment: Date) {
        observedThrough = max(observedThrough ?? moment, moment)
    }
}
