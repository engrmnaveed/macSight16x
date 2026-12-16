// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a decision's verdict line, beside the words of its row (`RowKey`: "Allowed", "Noted", "Held",
/// "Stopped") (`WordsKey` says how they are looked up): how a hold ended, when, and after how long; and what is said
/// where Sight could not hold or stop a connection.
///
/// "by you at 09:40:31, after Sight held it for 24 seconds" is B10's, with the guide's way of writing a short time
/// ("24 seconds", §7) for the frame's "24 s". Where the length is not known, "by you at 09:40:31" is `WhenPhrase`'s
/// "X at a time". The rest are proposals, listed in `docs/engineering/views.md` §12.9.
/// Nothing here says that Sight held or stopped a connection that the provider could not hold or stop.
enum DecisionKey: WordsKey {
    /// "Would have been held", for a Hold from a provider that cannot hold, or is not known to.
    case wouldHaveBeenHeld
    /// "Would have been stopped", for a Stop from a provider that cannot stop, or is not known to.
    case wouldHaveBeenStopped
    /// "Sight could only watch, so nothing was held or stopped."
    case couldOnlyWatch
    /// "Sight doesn't know whether it could hold or stop connections then."
    case enforcementNotKnown

    /// "waiting for you", after "Held".
    case waitingForYou
    /// "by you", after "Stopped".
    case byYou
    /// "with no answer", after "Stopped".
    case withNoAnswer
    /// "once, by you", after "Allowed".
    case onceByYou
    /// "for that session, by you", after "Allowed".
    case forThatSessionByYou
    /// "because you added it to its scope", after "Allowed".
    case becauseAddedToScope

    /// "by you at 09:40:31, after Sight held it for 24 seconds" (B10). Arguments: how it ended, the time, the length.
    case endedAtAfter
    /// "by you, after Sight held it for 24 seconds", where the time is not known. Arguments: how it ended, the length.
    case endedAfter

    // swiftlint:disable:next cyclomatic_complexity
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .wouldHaveBeenHeld:
            LocalizedStringResource(
                "Would have been held",
                comment: "The verdict of a decision no filter carried out: a connection that policy says to hold."
            )
        case .wouldHaveBeenStopped:
            LocalizedStringResource(
                "Would have been stopped",
                comment: "The verdict of a decision no filter carried out: a connection that policy says to stop."
            )
        case .couldOnlyWatch:
            LocalizedStringResource(
                "Sight could only watch, so nothing was held or stopped.",
                comment: "Under a verdict no filter carried out, because network protection was not running."
            )
        case .enforcementNotKnown:
            LocalizedStringResource(
                "Sight doesn't know whether it could hold or stop connections then.",
                comment: "Under a verdict that may or may not have been carried out."
            )
        case .waitingForYou:
            LocalizedStringResource("waiting for you", comment: "After 'Held' in a decision's verdict line.")
        case .byYou:
            LocalizedStringResource("by you", comment: "After 'Stopped' in a decision's verdict line.")
        case .withNoAnswer:
            LocalizedStringResource("with no answer", comment: "After 'Stopped' in a decision's verdict line.")
        case .onceByYou:
            LocalizedStringResource("once, by you", comment: "After 'Allowed' in a decision's verdict line.")
        case .forThatSessionByYou:
            LocalizedStringResource(
                "for that session, by you",
                comment: "After 'Allowed' in a decision's verdict line."
            )
        case .becauseAddedToScope:
            LocalizedStringResource(
                "because you added it to its scope",
                comment: "After 'Allowed' in a decision's verdict line."
            )
        case .endedAtAfter:
            LocalizedStringResource(
                "\(first) at \(second), after Sight held it for \(third)",
                comment: "A decision's verdict line. Arguments: how the hold ended, a clock time, a length of time."
            )
        case .endedAfter:
            LocalizedStringResource(
                "\(first), after Sight held it for \(second)",
                comment: "A decision's verdict line. Arguments: how the hold ended, a length of time."
            )
        }
    }
}
