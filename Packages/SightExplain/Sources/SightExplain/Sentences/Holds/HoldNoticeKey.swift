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
    /// "Your last answer didn't count, but what it added to the scope may still apply. Sight keeps trying to undo it.
    /// Scopes shows what applies now."
    case scopeNotUndone
    /// "Your last answer didn't count, but what it allowed for the session may still apply. Sight keeps trying to undo
    /// it. Scopes shows what applies now."
    case sessionNotUndone
    /// "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped."
    case changeRefused
    /// "Sight couldn't make that change, so it's still held. You can keep it stopped."
    case changeRefusedNothingWaits

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .alreadyStopped, .alreadyStoppedNotAdded, .alreadyStoppedNotForSession: stopped
        case .alreadyWentThrough, .alreadyWentThroughNotAdded, .alreadyWentThroughNotForSession: wentThrough
        case .scopeNotUndone, .sessionNotUndone: notUndone
        case .changeRefused, .changeRefusedNothingWaits: refused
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
                Your last answer didn't count, but what it allowed for the session may still apply. Sight keeps \
                trying to undo it. Scopes shows what applies now.
                """,
                comment: "On the hold prompt, when a permission given too late could not be removed. Scopes is a page."
            )
        default:
            LocalizedStringResource(
                """
                Your last answer didn't count, but what it added to the scope may still apply. Sight keeps trying to \
                undo it. Scopes shows what applies now.
                """,
                comment: "On the hold prompt, when an entry added too late could not be removed. Scopes is a page."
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
