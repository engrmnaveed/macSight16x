// SPDX-License-Identifier: Apache-2.0

/// What the hold prompt says when an answer did not do what its control said.
///
/// A notice speaks of the connection the person was asked about and of what the policy says now, never of what passed.
/// An answer that lasts changes the policy before the hold is answered, so where the answer came too late its change
/// was in force for a moment, and another connection can have passed by it.
public enum HoldNotice: Sendable, Hashable, CaseIterable {
    /// The person allowed it once, and the hold had already ended by Stop with nobody's answer. Said of no Keep
    /// stopped: that is what it asked for.
    case alreadyStopped
    /// The same, for an entry in the scope that was not made or was taken back.
    case alreadyStoppedNotAdded
    /// The same, for the session, whose permission was not made or was taken back.
    case alreadyStoppedNotForSession
    /// The person kept it stopped, and the hold had already ended by Pass with nobody's answer. Said of no Allow once:
    /// that is what it asked for.
    case alreadyWentThrough
    /// The same, for an entry in the scope that was not made or was taken back.
    case alreadyWentThroughNotAdded
    /// The same, for the session, whose permission was not made or was taken back.
    case alreadyWentThroughNotForSession
    /// The answer did not count, and the entry it added to the scope could not be taken back whole, so it may still
    /// apply. Whoever carried the answer out goes on trying, and the scopes' page lists the entry until it is gone.
    case scopeNotUndone
    /// The same, for what the session was allowed.
    case sessionNotUndone
    /// The change to the policy that the answer needs was refused, so nothing changed and the hold still waits.
    case changeRefused
    /// The same, for a hold whose flows have all closed: there is nothing left to allow once.
    case changeRefusedNothingWaits

    /// Its words.
    public var sentence: Sentence {
        let key: HoldNoticeKey = switch self {
        case .alreadyStopped: .alreadyStopped
        case .alreadyStoppedNotAdded: .alreadyStoppedNotAdded
        case .alreadyStoppedNotForSession: .alreadyStoppedNotForSession
        case .alreadyWentThrough: .alreadyWentThrough
        case .alreadyWentThroughNotAdded: .alreadyWentThroughNotAdded
        case .alreadyWentThroughNotForSession: .alreadyWentThroughNotForSession
        case .scopeNotUndone: .scopeNotUndone
        case .sessionNotUndone: .sessionNotUndone
        case .changeRefused: .changeRefused
        case .changeRefusedNothingWaits: .changeRefusedNothingWaits
        }
        return Sentence(body: key.text())
    }
}
