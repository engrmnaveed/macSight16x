// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of `HoldNotice` (`WordsKey` says how they are looked up). All are proposals, listed in
/// `docs/engineering/views.md` §12.11.
enum HoldNoticeKey: WordsKey {
    /// "It had already stopped by itself. Nothing was allowed."
    case alreadyStopped
    /// "It had already stopped by itself. Nothing was added."
    case alreadyStoppedNotAdded
    /// "It had already stopped by itself. Nothing new is allowed for this session."
    case alreadyStoppedNotForSession
    /// "It had already gone through by itself."
    case alreadyWentThrough
    /// "It had already gone through by itself. Nothing was added."
    case alreadyWentThroughNotAdded
    /// "It had already gone through by itself. Nothing new is allowed for this session."
    case alreadyWentThroughNotForSession
    /// "Your Add to scope didn't count, but what it added may still apply. Sight keeps trying to undo it."
    case scopeNotUndone
    /// "Your Allow for this session didn't count, but what it allowed may still apply. Sight keeps trying to undo it."
    case sessionNotUndone
    /// "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped."
    case changeRefused
    /// "Sight couldn't make that change, so it's still held. You can keep it stopped."
    case changeRefusedNothingWaits
    /// "What this adds has changed, so nothing was added. Read it again."
    case stepChanged
    /// "This keeps changing. You can keep it stopped, or allow it once it's still."
    case keepsChanging
    /// "This keeps changing. You can add it once it's still, or go back."
    case keepsChangingInStep
    /// "This may have moved or been hidden. Keep it stopped, or wait a second."
    case moved
    /// "This may have moved or been hidden. Add it in a second, or go back."
    case movedInStep

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .alreadyStopped, .alreadyStoppedNotAdded, .alreadyStoppedNotForSession: stopped
        case .alreadyWentThrough, .alreadyWentThroughNotAdded, .alreadyWentThroughNotForSession: wentThrough
        case .scopeNotUndone, .sessionNotUndone: notUndone
        case .changeRefused, .changeRefusedNothingWaits: refused
        case .stepChanged: Self.stepChangedWords
        case .keepsChanging, .keepsChangingInStep, .moved, .movedInStep: heldBack
        }
    }

    private var stopped: LocalizedStringResource {
        switch self {
        case .alreadyStoppedNotAdded:
            LocalizedStringResource(
                "It had already stopped by itself. Nothing was added.",
                comment: "On the hold prompt, when the person added a place to the scope after the time was up."
            )
        case .alreadyStoppedNotForSession:
            LocalizedStringResource(
                "It had already stopped by itself. Nothing new is allowed for this session.",
                comment: "On the hold prompt, when the person allowed a place for the session after the time was up."
            )
        default:
            LocalizedStringResource(
                "It had already stopped by itself. Nothing was allowed.",
                comment: "On the hold prompt, when the person allowed a connection once after its time was up."
            )
        }
    }

    private var wentThrough: LocalizedStringResource {
        switch self {
        case .alreadyWentThroughNotAdded:
            LocalizedStringResource(
                "It had already gone through by itself. Nothing was added.",
                comment: "On the hold prompt, when the person added a place to the scope after the time was up."
            )
        case .alreadyWentThroughNotForSession:
            LocalizedStringResource(
                "It had already gone through by itself. Nothing new is allowed for this session.",
                comment: "On the hold prompt, when the person allowed a place for the session after the time was up."
            )
        default:
            LocalizedStringResource(
                "It had already gone through by itself.",
                comment: "On the hold prompt, when the person kept a connection stopped after its time was up."
            )
        }
    }

    private var notUndone: LocalizedStringResource {
        switch self {
        case .sessionNotUndone:
            LocalizedStringResource(
                """
                Your Allow for this session didn't count, but what it allowed may still apply. Sight keeps trying to \
                undo it.
                """,
                comment: "When a permission given too late could not be removed. 'Allow for this session' is a button."
            )
        default:
            LocalizedStringResource(
                """
                Your Add to scope didn't count, but what it added may still apply. Sight keeps trying to undo it.
                """,
                comment: "When an entry added too late could not be removed. 'Add to scope' is a button."
            )
        }
    }

    private static let stepChangedWords = LocalizedStringResource(
        "What this adds has changed, so nothing was added. Read it again.",
        comment: "On the hold prompt, beside the button 'Add to scope': the sentence above it is a new one."
    )

    /// Why an answer that allows does not count now: one line of the prompt's width, above the answers.
    private var heldBack: LocalizedStringResource {
        switch self {
        case .keepsChangingInStep:
            LocalizedStringResource(
                "This keeps changing. You can add it once it's still, or go back.",
                comment: "On the hold prompt, above 'Add to scope' and 'Back'. One line, at most 408 points."
            )
        case .moved:
            LocalizedStringResource(
                "This may have moved or been hidden. Keep it stopped, or wait a second.",
                comment: """
                On the hold prompt, after it moved, could not be seen, or the displays changed. The answers that allow \
                count again in a second. One line, at most 408 points.
                """
            )
        case .movedInStep:
            LocalizedStringResource(
                "This may have moved or been hidden. Add it in a second, or go back.",
                comment: "The same, above the buttons 'Add to scope' and 'Back'. One line, at most 408 points."
            )
        default:
            LocalizedStringResource(
                "This keeps changing. You can keep it stopped, or allow it once it's still.",
                comment: """
                On the hold prompt, when connections come and close so often that no answer can allow them. One line, \
                at most 408 points.
                """
            )
        }
    }

    private var refused: LocalizedStringResource {
        switch self {
        case .changeRefusedNothingWaits:
            LocalizedStringResource(
                "Sight couldn't make that change, so it's still held. You can keep it stopped.",
                comment: "On the hold prompt, when a lasting answer could not be saved and nothing is left to allow."
            )
        default:
            LocalizedStringResource(
                "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped.",
                comment: "On the hold prompt, when a lasting answer could not be saved."
            )
        }
    }
}
