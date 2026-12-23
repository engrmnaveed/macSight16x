// SPDX-License-Identifier: Apache-2.0

import SightCore

/// An action on the review queue, or the undoing of one, that the person asked for. Nothing has happened yet, and it
/// holds no policy: `ReviewQueue.change` works out what it does to the policy in force.
public struct ReviewProposal: Sendable {
    /// One item it is for, and the change that makes for it.
    struct Part {
        let item: ReviewItemID
        let change: PolicyChange
    }

    enum Step {
        /// The action. It can be undone while the view it was asked for in is open.
        case act(ReviewAction, [Part], view: UInt64)
        /// The undoing of the action with this number.
        case undo(UInt64)
    }

    let step: Step

    /// What it is worked out from, besides the policy.
    let context: ReviewContext
}

/// What an action on the review queue, or the undoing of one, does to the policy in force when this was worked out.
///
/// The caller admits `policy` (`PolicyCompiler.admit(_:changedFrom:)`), compiles it, stores it and sends its table,
/// tells the filter what is `allowed` now, and only then hands the change to `ReviewQueue.accept`. If the policy is
/// refused at either of the first two steps the caller drops the change: the policy in force is as it was, and so is
/// the queue.
public struct ReviewChange: Sendable, Equatable {
    /// The changed policy.
    public let policy: Policy

    /// The items it decides, each of whose flows `policy` gives the verdict the action names once no pause stops it
    /// (`pauses`); or those it brings back.
    public let items: [ReviewItemID]

    /// The items it does not decide, and what overrules the action for each. They wait on.
    public let overruled: [ReviewItemID: ReviewOverruler]

    /// What the person allowed, by host, for the filter to end what they had kept stopped there (`HoldQueue.allow`).
    public let allowed: [PolicyChange]

    /// The live grants Stop ends, since a grant is read before Never. One for the whole agent held in its other
    /// projects too, so the words beside Stop must name it.
    public let ends: [Grant]

    /// The pauses that still stop flows of the items it decides, each once. The words that say what the person allowed
    /// must say that these hold. None for an undo, whose items say it themselves (`ReviewLine.pauses`).
    public let pauses: [ReviewPause]

    /// What accepting it does to the queue.
    let step: Step

    /// The policy it was worked out on.
    let base: Policy

    /// The queue's count of changes taken when this one was worked out.
    let turn: UInt64

    enum Step: Equatable {
        /// Take the items out.
        case act(ReviewAction, [PolicyEdit], view: UInt64)
        /// Bring the items back.
        case undo([ReviewItem])
    }

    /// Whether this may be stored: the policy in force is still the one it was worked out on. If not, `policy` lacks
    /// what the person changed since, a pause perhaps, and the change must be worked out again.
    public func isCurrent(for inForce: Policy) -> Bool {
        base == inForce
    }
}

/// Why an action on the review queue cannot be taken. The items wait on.
public enum ReviewRefusal: Error, Sendable, Equatable {
    /// None of the items waits and can take the action.
    case notOffered
    /// The policy would not do what the action says for any of them. What overrules it, for each item.
    case overruled([ReviewItemID: ReviewOverruler])
    /// The queue has moved on: another change was taken since this one was worked out, or what it would undo is no
    /// longer the last action. A policy stored for it may lack that other change.
    case outOfDate
}

/// An item that left the review queue for history, and why.
public struct ReviewedItem: Sendable, Equatable, Codable {
    /// Why an item is in history.
    public enum Outcome: Sendable, Hashable, Codable {
        /// The person took this action on it.
        case decided(ReviewAction)
        /// Nobody decided: its seven days were over, or newer items took its place.
        case undecided
        /// The person's own command stopped the flows, so there was nothing to decide.
        case personsCommand
        /// Undo brought back an earlier item about the same program and place, which now counts this one's flows too.
        case joined(ReviewItemID)
    }

    /// The item.
    public let item: ReviewItem

    /// Why it left.
    public let outcome: Outcome
}
