// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The word of the 4× row's Verdict column (B4): what the policy did with the row's connections, from the line's
/// verdict, its reason and its hold, never guessed from the kind of actor.
///
/// It says no more than the burst knows (hard rule 12). "Stopped" and "Stopped by you" are said only of a line the
/// policy stopped or the person kept stopped; "New" only of a note that is a first contact; a flowing line takes the
/// strictest word any of its connections earns, and for passes only one that is true of every one of them:
///
/// - **Held line:** "Held" while it waits, or when it closed with no answer known; "Stopped by you" when kept stopped;
///   "Stopped" when it stopped by itself; "Allowed" when the person let it through (Allow once, Allow for this session,
///   Add to scope).
/// - **Stopped line:** "Stopped", for any reason.
/// - **Flowing line,** by its connections' latest records (`Burst.Decisions`): "Held" for a hold that came with no
///   facts of a hold; otherwise "New" for a note when the line is the actor's first contact, else "Noted"; otherwise
///   "Seen only" when nothing decided on one of them (no filter ran, the lead's ruling D15); otherwise "In scope" when
///   a scope passed every one, and "Allowed" when anything else passed one.
/// - An event that is not a connection reads "Not a connection".
public enum VerdictWord: Sendable, Hashable, CaseIterable {
    case inScope
    case allowed
    case new
    case noted
    case held
    case stopped
    case stoppedByYou
    case notAConnection
    case notDecided

    /// The word of a burst's row, or `nil` for a flowing or stopped burst left with no connection, which has no row
    /// (`Sentence.connection(_:at:depth:context:)`).
    public init?(_ burst: Burst) {
        switch burst.line {
        case let .held(hold):
            self = Self.held(hold.outcome)
        case .stopped:
            guard burst.connections > 0 else { return nil }
            self = .stopped
        case .flowing:
            guard burst.connections > 0 else { return nil }
            self = Self.flowing(burst.decisions, firstContact: burst.firstContact.forActor)
        }
    }

    /// The word as a cell shows it.
    public var text: String {
        key.text()
    }

    private var key: RowKey {
        switch self {
        case .inScope: .inScope
        case .allowed: .allowed
        case .new: .new
        case .noted: .noted
        case .held: .held
        case .stopped: .stopped
        case .stoppedByYou: .stoppedByYou
        case .notAConnection: .notAConnection
        case .notDecided: .notDecided
        }
    }

    private static func held(_ outcome: HoldFacts.Outcome) -> VerdictWord {
        switch outcome {
        case .waiting: .held
        case .keptStoppedByYou: .stoppedByYou
        case .stoppedAtTimeout: .stopped
        case .allowedOnce, .allowedForSession, .addedToScope: .allowed
        }
    }

    private static func flowing(_ decisions: Burst.Decisions, firstContact: Observed<Bool>) -> VerdictWord {
        if decisions.heldOrStopped > 0 {
            return .held
        }
        if decisions.noted > 0 {
            return firstContact == .known(true) ? .new : .noted
        }
        if decisions.notDecided > 0 {
            return .notDecided
        }
        return decisions.passedOtherwise > 0 ? .allowed : .inScope
    }
}
