// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Checks a stream of session events, one event at a time, against the contract on `SessionSource`.
///
/// Pure: it reads only the events it is given. The seam's tests run every stream they make through it. It keeps every
/// session the stream has reported, so it is meant for tests and measurements, not for a stream that runs for days.
///
/// A stream starts inside its opening, which like a resync is a run that ends with the `resynchronized` marker. Inside
/// a run the time rule does not apply (a resync's events report no moment after its own), the order of outer and inner
/// sessions is checked across the run, and what follows the marker is held to the latest moment the run carried.
/// Outside a run the order is checked among the sessions opened at one moment: the engine starts a session when an
/// answer names it as a process's own, so a session that a walk named only as an outer one may start later.
public struct SessionStreamAudit: Sendable {
    /// One event that breaks one rule.
    public struct Violation: Sendable, Hashable {
        /// The event's position in the stream, counted from zero.
        public let index: Int
        /// The rule it breaks.
        public let rule: Rule
        /// The session the event reports, or `nil` for a gap or a marker.
        public let session: SessionRoot?
    }

    /// A run under way, the stream's opening or a resync: what it has restated and ended so far.
    private struct Run: Sendable {
        /// The moment a resync describes, the end of the gap before it; `nil` for the opening, which has no bound.
        let moment: Date?
        /// The latest moment the run has carried: what follows its marker is no earlier.
        var latest: Date?
        var opened: [SessionRoot: AgentSession] = [:]
        var ended: Set<SessionRoot> = []
        /// Every session named among the bounds of a session the run opened.
        var namedAsBound: Set<SessionRoot> = []
        var count = 0
    }

    /// Every violation found so far, in stream order.
    public private(set) var violations: [Violation] = []

    /// The latest record of every session the reader holds going on.
    private var held: [SessionRoot: AgentSession] = [:]
    /// Every session whose life the stream has said is over: ended, opened already over, or left out of a resync.
    private var over: Set<SessionRoot> = []
    /// Every session named among the bounds of a session the stream opened at `namedAt`, outside a run.
    private var namedAsBound: Set<SessionRoot> = []
    private var namedAt: Date?
    /// The run under way. A stream starts inside its opening.
    private var run: Run? = Run(moment: nil)
    /// The last moment observed, while the stream says observing has stopped, until the gap that ends it.
    private var notObservingSince: Date?
    /// The latest moment reported outside a run, gap ends and the latest moment a run carried included, and whether it
    /// was a gap's end.
    private var latest: Date?
    private var latestIsGapEnd = false
    private var index = 0

    /// Makes an audit of a stream from its first event.
    public init() {}

    /// Every violation in a recorded stream, in stream order. With `finished`, the stream must have ended every run it
    /// began (`finish()`).
    public static func violations(in events: some Sequence<SessionEvent>, finished: Bool = false) -> [Violation] {
        var audit = SessionStreamAudit()
        for event in events {
            audit.check(event)
        }
        if finished {
            audit.finish()
        }
        return audit.violations
    }

    /// Whether a run, the opening or a resync, is under way: the stream has not yet sent the marker that ends it.
    public var isInsideRun: Bool {
        run != nil
    }

    /// The sessions the reader holds going on, as the stream has told it.
    public var goingOn: [SessionRoot: AgentSession] {
        held
    }

    /// Notes that the stream must have ended every run it began by now. A run still under way is a breach,
    /// `brokenResync(.runNotEnded)`, at the position of the next event: added to `violations` and returned.
    @discardableResult
    public mutating func finish() -> Violation? {
        guard isInsideRun else { return nil }
        let breach = Violation(index: index, rule: .brokenResync(.runNotEnded), session: nil)
        violations.append(breach)
        return breach
    }

    /// Checks the stream's next event, and adds what it breaks to `violations`.
    public mutating func check(_ event: SessionEvent) {
        if run == nil {
            checkLive(event)
        } else {
            checkInRun(event)
        }
        index += 1
    }
}

private extension SessionStreamAudit {
    mutating func checkLive(_ event: SessionEvent) {
        if notObservingSince != nil, event.session != nil {
            report(.eventWhileNotObserving, event.session?.root)
        }
        switch event {
        case let .notObserving(since):
            observe(since, nil)
            if notObservingSince != nil {
                report(.notObservingTwice, nil)
            }
            notObservingSince = since
        case let .opened(session, moment):
            observe(moment, session.root)
            if namedAt != moment {
                namedAt = moment
                namedAsBound = []
            }
            opened(session)
        case let .changed(session, moment):
            observe(moment, session.root)
            changed(session)
        case let .ended(session, moment):
            observe(moment, session.root)
            ended(session)
        case let .gap(gap):
            checkGap(gap)
        case .resynchronized:
            report(.brokenResync(.markerWithoutResync), nil)
        }
    }

    /// Inside a run only restatements, ends of what the reader held, a new fall behind and the marker belong.
    mutating func checkInRun(_ event: SessionEvent) {
        switch event {
        case let .opened(session, moment):
            countInRun(moment, session.root)
            openedInRun(session)
        case let .ended(session, moment):
            countInRun(moment, session.root)
            endedInRun(session)
        case let .changed(session, _):
            report(.brokenResync(.changeInResync), session.root)
        case let .gap(gap) where gap.reason.startsResync:
            checkGap(gap)
        case .gap:
            report(.brokenResync(.otherGapInResync), nil)
        case .resynchronized:
            finishRun()
        case .notObserving:
            report(.brokenResync(.notObservingInRun), nil)
        }
    }

    mutating func opened(_ session: AgentSession) {
        let root = session.root
        if over.contains(root) {
            report(.afterEnd, root)
            return
        }
        if held[root] != nil {
            report(.openedTwice, root)
            return
        }
        if namedAsBound.contains(root) {
            report(.innerBeforeOuter, root)
        }
        namedAsBound.formUnion(session.bounds)
        if session.life.isEnded {
            over.insert(root)
        } else {
            held[root] = session
        }
    }

    mutating func changed(_ session: AgentSession) {
        guard let previous = heldRecord(session.root) else { return }
        if session.life.isEnded {
            report(.lifeMismatch, session.root)
        } else if session == previous {
            report(.heartbeat, session.root)
        }
        checkFirstSight(previous, session)
        held[session.root] = session
    }

    mutating func ended(_ session: AgentSession) {
        guard let previous = heldRecord(session.root) else { return }
        if !session.life.isEnded {
            report(.lifeMismatch, session.root)
        }
        checkFirstSight(previous, session)
        held[session.root] = nil
        over.insert(session.root)
    }

    /// The record of a session the reader holds going on, or `nil` after reporting why there is none.
    mutating func heldRecord(_ root: SessionRoot) -> AgentSession? {
        if let record = held[root] {
            return record
        }
        report(over.contains(root) ? .afterEnd : .notOpened, root)
        return nil
    }

    /// The facts a session keeps from its first report.
    mutating func checkFirstSight(_ previous: AgentSession, _ session: AgentSession) {
        // A chain lists the same sessions for the session's life, and its doubt, once said, stays.
        let chainChanged = previous.chain.sessions != session.chain.sessions
            || (!previous.chain.isComplete && session.chain.isComplete)
        if previous.agent != session.agent || previous.registry != session.registry
            || previous.replaced != session.replaced || previous.firstSeen != session.firstSeen
            || previous.firstSeenIsStart != session.firstSeenIsStart || previous.host != session.host || chainChanged
        {
            report(.firstSightChanged, session.root)
        }
    }

    /// Notes a moment reported outside a run, which must not be before one reported already.
    mutating func observe(_ time: Date, _ root: SessionRoot?) {
        if let latest, time < latest {
            report(.timeWentBack(latestIsGapEnd ? .eventBeforeGapEnd : .eventBeforeEarlierEvent), root)
        }
        advance(to: time, isGapEnd: false)
    }

    mutating func advance(to time: Date, isGapEnd: Bool) {
        if latest.map({ time > $0 }) ?? true {
            latest = time
            latestIsGapEnd = isGapEnd
        }
    }

    /// A gap reports its start and then its end. One that starts a resync starts at the last moment the reader was
    /// given, and voids a resync under way. One that ends a time of not observing starts at its last moment observed.
    mutating func checkGap(_ gap: ObservationGap) {
        if let latest, gap.from < latest {
            report(.timeWentBack(.gapBeforeEarlierMoment), nil)
        } else if let latest, gap.from > latest, gap.reason.startsResync {
            report(.brokenResync(.gapNotAtLastMoment), nil)
        }
        if let since = notObservingSince {
            if gap.from != since {
                report(.gapNotFromLastObserved, nil)
            }
            notObservingSince = nil
        }
        advance(to: gap.to, isGapEnd: true)
        if gap.reason.startsResync {
            run = Run(moment: gap.to)
        }
    }
}

private extension SessionStreamAudit {
    /// A session event in a run reports no moment after a resync's own, and the run stays within a reader's buffer.
    /// Each change is made in place, through the optional, so that a long run is not copied at every event.
    mutating func countInRun(_ time: Date, _ root: SessionRoot) {
        guard run != nil else { return }
        run?.count += 1
        if let moment = run?.moment, time > moment {
            report(.brokenResync(.momentAfterResync), root)
        }
        if run?.latest.map({ time > $0 }) ?? true {
            run?.latest = time
        }
        if run?.count == ProviderStream.bufferLimit - 1 {
            report(.brokenResync(.tooLarge), root)
        }
    }

    /// A session restated as it stands, or one the reader did not hold: new, or begun and over in the lost span.
    mutating func openedInRun(_ session: AgentSession) {
        let root = session.root
        guard run != nil else { return }
        if over.contains(root) {
            report(.afterEnd, root)
            return
        }
        if run?.opened[root] != nil {
            report(.openedTwice, root)
            return
        }
        if run?.ended.contains(root) == true {
            report(.brokenResync(.openedAndEnded), root)
            return
        }
        if let previous = held[root] {
            if session.life.isEnded {
                report(.lifeMismatch, root)
            }
            checkFirstSight(previous, session)
        }
        if run?.namedAsBound.contains(root) == true {
            report(.innerBeforeOuter, root)
        }
        run?.namedAsBound.formUnion(session.bounds)
        run?.opened[root] = session
    }

    /// The final record, in a resync, of a session the reader held going on that ended in the lost span.
    mutating func endedInRun(_ session: AgentSession) {
        let root = session.root
        guard run != nil else { return }
        if over.contains(root) || run?.ended.contains(root) == true {
            report(.afterEnd, root)
            return
        }
        if run?.opened[root] != nil {
            report(.brokenResync(.openedAndEnded), root)
            return
        }
        guard let previous = held[root] else {
            report(.notOpened, root)
            return
        }
        if !session.life.isEnded {
            report(.lifeMismatch, root)
        }
        checkFirstSight(previous, session)
        run?.ended.insert(root)
    }

    /// The marker: what the run restated going on is held, what it ended or opened already over is over, and what the
    /// reader held that it left out ended inside its gap. What follows reports no moment earlier than the run carried.
    mutating func finishRun() {
        guard let finishing = run else { return }
        if let carried = finishing.latest {
            advance(to: carried, isGapEnd: false)
        }
        for root in held.keys where finishing.opened[root] == nil {
            over.insert(root)
        }
        held = [:]
        for (root, session) in finishing.opened {
            if session.life.isEnded {
                over.insert(root)
            } else {
                held[root] = session
            }
        }
        run = nil
    }

    mutating func report(_ rule: Rule, _ session: SessionRoot?) {
        violations.append(Violation(index: index, rule: rule, session: session))
    }
}
