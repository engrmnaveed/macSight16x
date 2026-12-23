// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the person can do about a review item, for next time (policy-engine §9, `docs/decisions.md` #51 d).
public enum ReviewAction: String, Sendable, Codable, Hashable, CaseIterable {
    /// Put the destination in the actor's May reach list for the project.
    case addToScope
    /// Let the session reach the destination until it ends.
    case allowForSession
    /// Let the actor reach the destination for an hour.
    case allowForOneHour
    /// Put the destination in the actor's Never list for the project.
    case stop
}

/// What a hold that ended leaves for the person to look over: what happened, and the other choice for next time.
///
/// It holds only what may be stored (`HoldRecord`). For a browser it says that something was held and how it ended, and
/// offers nothing, since it does not say where.
public struct ReviewItem: Sendable, Equatable, Codable {
    /// Where the item goes.
    public enum Place: String, Sendable, Codable, Hashable, CaseIterable {
        /// The review queue, to be decided.
        case queue
        /// History only: the person's own command did it, so there is nothing to decide.
        case history
    }

    /// Identifies the item.
    public let id: ReviewItemID

    /// The hold it is about.
    public let hold: HoldID

    /// What was held.
    public let record: HoldRecord

    /// How the hold ended.
    public let ending: HoldEnding

    /// Whether the person was asked (`HoldEnd.wasShown`). If not, the item says so.
    public let wasShown: Bool

    /// How many flows it stands for: those that joined the hold, and the retries stopped since by the same answer.
    public private(set) var flows: Int

    /// When the first of them was paused.
    public let firstSeen: PolicyTime

    /// When the hold ended, or the last retry was stopped. Never before `firstSeen`, even if the Mac's clock was set
    /// back while the hold waited. For a browser, when its flow was paused: when its hold ended is not kept
    /// (`HoldEnd.endedToStore`).
    public private(set) var lastSeen: PolicyTime

    /// Makes the item a hold leaves.
    public init(id: ReviewItemID, _ end: HoldEnd) {
        self.id = id
        hold = end.hold
        record = end.record
        ending = end.ending
        wasShown = end.wasShown
        flows = end.joined
        firstSeen = end.record.paused.wall
        lastSeen = max(end.record.paused.wall, end.endedToStore ?? end.record.paused.wall)
    }

    /// Counts a retry that the same answer stopped. One that another answer stopped is not counted.
    public mutating func count(_ stop: KeptStop) {
        guard stop.hold == hold else { return }
        flows = flows == .max ? .max : flows + 1
        lastSeen = max(lastSeen, stop.stopped.wall)
    }

    /// Where the item goes. Only a pause sends it to history: whatever else stopped or passed the flows, an answer or a
    /// setting, the person may want the other choice next time.
    public var place: Place {
        ending == .stoppedByPause ? .history : .queue
    }

    /// The other choices, for next time: to let such flows through if these were stopped or will be held again, and to
    /// stop them if these went through. Only what would change the next answer is offered.
    public var offers: [ReviewAction] {
        guard let reach = record.reach else { return [] }
        return ReviewAction.allCases.filter { action in
            switch action {
            case .addToScope: !ending.lets(.scope) && reach.mayReach != nil
            case .allowForSession: !ending.lets(.session) && reach.sessionGrant != nil
            case .allowForOneHour: !ending.lets(.session) && reach.actorGrant != nil
            case .stop: ending.verdict == .pass && reach.never != nil
            }
        }
    }
}

private extension HoldEnding {
    /// How far an answer already lets the next flow through.
    enum Lasting: Int {
        case notAtAll, session, scope
    }

    /// Whether the answer already lets the next flow through at least that far.
    func lets(_ far: Lasting) -> Bool {
        let given: Lasting = switch self {
        case .addedToScope: .scope
        case .allowedForSession: .session
        case .keptStopped, .allowedOnce, .stoppedByPause, .timedOut, .noApp, .noRoom: .notAtAll
        }
        return given.rawValue >= far.rawValue
    }
}
