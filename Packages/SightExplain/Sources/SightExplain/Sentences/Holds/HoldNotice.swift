// SPDX-License-Identifier: Apache-2.0

/// What the hold prompt says when an answer did not do what its control said, or cannot count for now.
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
    /// An Add to scope did not count, and the entry it added could not be taken back whole, so it may still apply.
    /// Whoever carried the answer out goes on trying. It names the answer, since a later one may have counted.
    case scopeNotUndone
    /// The same, for an Allow for this session and what it allowed.
    case sessionNotUndone
    /// The change to the policy that the answer needs was refused, so nothing changed and the hold still waits.
    case changeRefused
    /// The same, for a hold whose flows have all closed: there is nothing left to allow once.
    case changeRefusedNothingWaits
    /// What the step for the scope named is not what an entry would be for now, so nothing was added. The step stands
    /// with its new words, to be read again.
    case stepChanged
    /// Flows keep joining and closing, so for a while no answer that allows has counted for long. Keep stopped does.
    /// One line, as the three below are: it stands in the place above the answers.
    case keepsChanging
    /// The same, while the step for the scope stands in place of the answers.
    case keepsChangingInStep
    /// The panel moved, or could not be seen for a time, so an answer that allows waits a second. Keep stopped does
    /// not. Which of the two it was is not said, nor what did it, which Sight is not told.
    case moved
    /// The same, while the step for the scope stands in place of the answers.
    case movedInStep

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
        case .stepChanged: .stepChanged
        case .keepsChanging: .keepsChanging
        case .keepsChangingInStep: .keepsChangingInStep
        case .moved: .moved
        case .movedInStep: .movedInStep
        }
        return Sentence(body: key.text())
    }
}
