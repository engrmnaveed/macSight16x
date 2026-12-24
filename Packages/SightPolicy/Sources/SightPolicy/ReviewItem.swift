// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What one program did at one place, for the person to look over: what happened last, how often, and the other choice
/// for next time. One session of an agent, or one app, and one destination (`ReviewKey`).
///
/// It holds only what may be stored (`HoldRecord`). For a browser it says that something was noted, held or stopped,
/// and never where. What the person can do about it is on its line (`ReviewLine.offers`), and comes from the policy in
/// force and never from what decided the item's flows, which may be days ago.
public struct ReviewItem: Sendable, Equatable, Codable {
    /// What happened.
    public enum Cause: Sendable, Hashable, Codable {
        /// The flow went through, and was noted.
        case noted
        /// The flow was stopped with nobody asked, by a setting or by the person's own command (`HoldRecord.reason`).
        case stopped
        /// The flow was held, and the hold ended so. Whether the person was asked is in the item's two numbers, since
        /// one answer can end flows they were shown and flows they were not.
        case held(HoldEnding)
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

    /// The holds answered Keep stopped whose retries it counts, the last one last. At one place it keeps as many as one
    /// answer can end (`HoldQueue.mostForOneActor`): a retry is named after the hold that its own name waited on, and
    /// each of them may have had flows of other names. A browser's item is for every site, so it keeps as many as the
    /// filter remembers (`KeptStops.most`): an identifier says nothing of where.
    public private(set) var keptStopped: [HoldID]

    /// How many flows it stands for, with the retries stopped since by an answer of Keep stopped.
    public private(set) var flows: Int

    /// How many of them were held and the person was asked about (`HoldEnd.flowsShown`).
    public private(set) var flowsShown: Int

    /// How many of them were held and the person was not asked about (`HoldEnd.flowsNotShown`).
    ///
    /// The item says so of these alone, and never of all it stands for while `flowsShown` is not zero. Those in neither
    /// number need no word on it: noted or stopped with no hold, a retry, given up on by the program, or stopped by a
    /// pause.
    public private(set) var flowsNotShown: Int

    /// When the first of them was seen.
    public private(set) var firstSeen: PolicyTime

    /// When the last of them was seen, or the last hold ended. Never before `firstSeen`, even if the Mac's clock was
    /// set back meanwhile. For a browser, when its flow was paused: when a hold of it ended is not kept
    /// (`HoldEnd.endedToStore`).
    public private(set) var lastSeen: PolicyTime

    /// Makes the item a hold leaves.
    public init(id: ReviewItemID, _ end: HoldEnd) {
        self.id = id
        cause = .held(end.ending)
        record = end.record
        keptStopped = end.ending == .keptStopped ? [end.hold] : []
        flows = end.joined
        flowsShown = end.flowsShown
        flowsNotShown = end.flowsNotShown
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
        keptStopped = []
        flows = 1
        flowsShown = 0
        flowsNotShown = 0
        firstSeen = flow.paused.wall
        lastSeen = flow.paused.wall
    }

    /// Counts a retry that an answer it knows stopped. One that another answer stopped is not counted.
    public mutating func count(_ stop: KeptStop) {
        guard keptStopped.contains(stop.hold) else { return }
        flows = Self.sum(flows, 1)
        lastSeen = max(lastSeen, stop.stopped.wall)
    }

    /// Takes in another item with the same key. This one keeps its identifier, says what happened last, and counts the
    /// flows of both, those the person was asked about and those they were not each by themselves.
    mutating func absorb(_ other: ReviewItem) {
        let answers: [HoldID]
        if other.lastSeen >= lastSeen {
            cause = other.cause
            record = other.record
            answers = keptStopped + other.keptStopped
        } else {
            answers = other.keptStopped + keptStopped
        }
        keptStopped = answers.suffix(record.place == .notKept ? KeptStops.most : HoldQueue.mostForOneActor)
        flows = Self.sum(flows, other.flows)
        flowsShown = Self.sum(flowsShown, other.flowsShown)
        flowsNotShown = Self.sum(flowsNotShown, other.flowsNotShown)
        firstSeen = min(firstSeen, other.firstSeen)
        lastSeen = max(lastSeen, other.lastSeen)
    }

    private static func sum(_ flows: Int, _ more: Int) -> Int {
        let sum = flows.addingReportingOverflow(more)
        return sum.overflow ? .max : sum.partialValue
    }

    /// Where the item goes. A stop by the person's own command goes to history: a pause, a Stop rule, a Never entry.
    /// Whatever else was noted, held or stopped, by an answer or by a setting, the person may want otherwise next time.
    public var place: Place {
        switch cause {
        case .noted: .queue
        case .held(.stoppedByPause): .history
        case .held: .queue
        case .stopped: record.reason.isPersonsCommand ? .history : .queue
        }
    }
}

private extension ReasonCode {
    /// Whether a stop for this reason was the person's own command. One that an enclosing session caused may have been
    /// a pause of the outer agent or a setting; the reason does not say which, so it is not taken for a command. Nor is
    /// a scope's setting for something new, which is what stops a flow in a scope that reaches anywhere, its address
    /// known (`inScopeNew`) or not (`destinationNotKnown`).
    var isPersonsCommand: Bool {
        switch self {
        case .pausedActor, .pausedAllAgents, .rule, .never: true
        case .lockdown, .onNewFloor, .outerSession, .inScopeNew, .destinationNotKnown: false
        // None of these stops a flow.
        case .grant, .watch, .inScope, .alwaysAsk, .scored, .noScope, .otherAccount: false
        }
    }
}
