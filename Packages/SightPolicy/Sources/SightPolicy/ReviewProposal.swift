// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What an action on the review queue, or the undoing of one, would do. Nothing has happened yet.
///
/// The caller admits `policy` (`AdmittedPolicy`), compiles it, stores it and sends its table, tells the filter what is
/// `allowed` now, and only then hands the proposal to `ReviewQueue.accept`. If the policy is refused at either of the
/// first two steps the caller drops the proposal: the policy in force is as it was, and so is the queue.
public struct ReviewProposal: Sendable, Equatable {
    /// The changed policy.
    public let policy: Policy

    /// The items it decides, or brings back.
    public let items: [ReviewItemID]

    /// What the person allowed, by host, for the filter to end what they had kept stopped there (`HoldQueue.allow`).
    public let allowed: [PolicyChange]

    /// What accepting it does to the queue.
    let step: Step

    /// The queue's count of proposals taken when this one was made. Another one taken since makes this one out of date.
    let turn: UInt64

    enum Step: Equatable {
        /// Take the items out. The action can be undone while the view it was taken in is open.
        case act(ReviewAction, [PolicyEdit], view: UInt64)
        /// Bring the items back.
        case undo([ReviewItem])
    }
}

/// Why an action on the review queue cannot be taken.
public enum ReviewRefusal: Error, Sendable, Equatable {
    /// None of the items offers the action, or none of them waits.
    case notOffered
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
    }

    /// The item.
    public let item: ReviewItem

    /// Why it left.
    public let outcome: Outcome
}
