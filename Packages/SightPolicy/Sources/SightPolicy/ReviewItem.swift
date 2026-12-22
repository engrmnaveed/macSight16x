// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What one program did at one place, for the person to look over: what happened last, how often, and the other choice
/// for next time. One session of an agent, or one app, and one destination (`ReviewKey`).
///
/// It holds only what may be stored (`HoldRecord`). For a browser it says that something was noted, held or stopped,
/// and offers nothing, since it does not say where.
public struct ReviewItem: Sendable, Equatable, Codable {
    /// What happened.
    public enum Cause: Sendable, Hashable, Codable {
        /// The flow went through, and was noted.
        case noted
        /// The flow was stopped with nobody asked, by a setting or by the person's own command (`HoldRecord.reason`).
        case stopped
        /// The flow was held, and the hold ended so. If the person was never shown it, the item says so: nobody was
        /// asked.
        case held(HoldEnding, wasShown: Bool)
    }

    /// Where the item goes.
    public enum Place: String, Sendable, Codable, Hashable, CaseIterable {
        /// The review queue, to be decided.
        case queue
        /// History only: the person's own command did it, so there is nothing to decide.
        case history
    }

    /// Identifies the item.
    public let id: ReviewItemID

    /// What happened last.
    public private(set) var cause: Cause

    /// The last flow, and why it got its verdict.
    public private(set) var record: HoldRecord

    /// The last hold, or `nil` if there was none.
    public private(set) var hold: HoldID?

    /// How many flows it stands for, with the retries stopped since by an answer of Keep stopped.
    public private(set) var flows: Int

    /// When the first of them was seen.
    public private(set) var firstSeen: PolicyTime

    /// When the last of them was seen, or the last hold ended. Never before `firstSeen`, even if the Mac's clock was
    /// set back meanwhile. For a browser, when its flow was paused: when a hold of it ended is not kept
    /// (`HoldEnd.endedToStore`).
    public private(set) var lastSeen: PolicyTime

    /// Makes the item a hold leaves.
    public init(id: ReviewItemID, _ end: HoldEnd) {
        self.id = id
        cause = .held(end.ending, wasShown: end.wasShown)
        record = end.record
        hold = end.hold
        flows = end.joined
        firstSeen = end.record.paused.wall
        lastSeen = max(end.record.paused.wall, end.endedToStore ?? end.record.paused.wall)
    }

    /// Makes the item a flow leaves that was noted or stopped as it was decided, or `nil` for one that leaves none: it
    /// passed; it is held, and its hold leaves an item when it ends; or it is another person's, which is shown and
    /// never brought up (`docs/decisions.md` #62 a). The flow is given as it would be if it were held then.
    public init?(id: ReviewItemID, _ flow: HeldFlow, decided verdict: Verdict) {
        guard !flow.isOtherAccount else { return nil }
        switch verdict {
        case .note: cause = .noted
        case .stop: cause = .stopped
        case .pass, .hold: return nil
        }
        self.id = id
        record = HoldRecord(flow)
        hold = nil
        flows = 1
        firstSeen = flow.paused.wall
        lastSeen = flow.paused.wall
    }

    /// Counts a retry that the same answer stopped. One that another answer stopped is not counted.
    public mutating func count(_ stop: KeptStop) {
        guard stop.hold == hold else { return }
        add(flows: 1)
        lastSeen = max(lastSeen, stop.stopped.wall)
    }

    /// Takes in another item with the same key. This one keeps its identifier, and says what happened last.
    mutating func absorb(_ other: ReviewItem) {
        if other.lastSeen >= lastSeen {
            cause = other.cause
            record = other.record
            hold = other.hold ?? hold
        } else {
            hold = hold ?? other.hold
        }
        add(flows: other.flows)
        firstSeen = min(firstSeen, other.firstSeen)
        lastSeen = max(lastSeen, other.lastSeen)
    }

    private mutating func add(flows more: Int) {
        let sum = flows.addingReportingOverflow(more)
        flows = sum.overflow ? .max : sum.partialValue
    }

    /// Where the item goes. A stop by the person's own command goes to history: a pause, a Stop rule, a Never entry.
    /// Whatever else was noted, held or stopped, by an answer or by a setting, the person may want otherwise next time.
    public var place: Place {
        switch cause {
        case .noted: .queue
        case .held(.stoppedByPause, _): .history
        case .held: .queue
        case .stopped: record.reason.isPersonsCommand ? .history : .queue
        }
    }
}

// MARK: What it offers

public extension ReviewItem {
    /// The choices for next time, if the session still runs: only what would change the next answer, and reaches no
    /// wider than where the item's flows went.
    var offers: [ReviewAction] {
        guard let reach = record.reach, !isSettled else { return [] }
        return ReviewAction.allCases.filter { action in
            switch action {
            case .addToScope: !lets(.scope) && reach.mayReach != nil
            case .allowForSession: !lets(.session) && reach.sessionGrant != nil
            case .allowForOneHour: !lets(.session) && reach.actorGrant != nil
            case .stop: reach.never != nil
            }
        }
    }

    /// The choices while these sessions run. Nothing can be allowed for a session that has ended.
    func offers(live: Set<SessionRoot>) -> [ReviewAction] {
        let isLive = record.reach?.session.map { live.contains($0.root) } ?? false
        return isLive ? offers : offers.filter { $0 != .allowForSession }
    }

    /// Whether the person's own word stands whatever a scope or a grant says: a command that stopped the flow, or a
    /// rule that notes it.
    private var isSettled: Bool {
        switch cause {
        case .noted: record.reason == .rule
        case .stopped: place == .history
        case .held: false
        }
    }

    /// How far an answer already lets the next flow through.
    private enum Lasting: Int {
        case notAtAll, session, scope
    }

    /// Whether the answer already lets the next flow through at least that far.
    private func lets(_ far: Lasting) -> Bool {
        let given: Lasting = switch cause {
        case .held(.addedToScope, _): .scope
        case .held(.allowedForSession, _): .session
        case .noted, .stopped, .held: .notAtAll
        }
        return given.rawValue >= far.rawValue
    }
}

private extension ReasonCode {
    /// Whether a stop for this reason was the person's own command. One that an enclosing session caused may have been
    /// a pause of the outer agent or a setting; the reason does not say which, so it is not taken for a command.
    var isPersonsCommand: Bool {
        switch self {
        case .pausedActor, .pausedAllAgents, .rule, .never: true
        case .lockdown, .onNewFloor, .outerSession: false
        // None of these stops a flow.
        case .grant, .watch, .inScope, .inScopeNew, .alwaysAsk, .scored, .noScope: false
        }
    }
}
