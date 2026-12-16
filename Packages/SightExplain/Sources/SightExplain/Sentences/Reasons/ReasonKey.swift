// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPolicy

/// The words of each reason code (`WordsKey` says how they are looked up), one key for each form: a whole sentence
/// that follows a verdict ("Stopped: … It's outside its scope.") or stands under it in the detail.
///
/// Lockdown's reason is `AnswerKey.outsideScope`, the copy guide's own (§3, Stopped), so it has no key here. Every
/// other sentence is a proposal, listed in `docs/engineering/views.md` §12.9. None says that Sight stopped, held or
/// protected anything: the verdict's line says what was done, and says nothing where nothing could be (`DecisionKey`).
/// None says what a list does beyond where the connection was found, as policy-engine §3.1 asks: under a scope that
/// lets new destinations through, a Never entry on a name does not stop a program that avoids the name.
enum ReasonKey: WordsKey {
    /// "Paused by you." (policy-engine §2, step 1).
    case pausedActor
    /// "You paused all agents."
    case pausedAllAgents
    /// "A rule you set decided this."
    case rule
    /// "You allowed it for a limited time."
    case grant
    /// "Watch is on, so Sight only watched it."
    case watch
    /// "It's within its scope."
    case inScope
    /// "Its scope covers anywhere, and this is new for it."
    case inScopeNew
    /// "It's on the Always ask list in its scope."
    case alwaysAsk
    /// "It's on the Never list in its scope."
    case never
    /// "What Sight noticed about it decided this."
    case scored
    /// "It's new, and its scope says to note what's new."
    case onNewNote
    /// "It's new, and its scope says to hold what's new."
    case onNewHold
    /// "It's new, and its scope says to stop what's new."
    case onNewStop
    /// "It's new, and its scope has a setting for what's new.", where the verdict says no more.
    case onNewSetting
    /// "It has no scope."
    case noScope
    /// "Claude Code started it, and its scope is stricter." The argument is the enclosing agent.
    case outerNamed
    /// "The agent that started it has a stricter scope."
    case outerNotNamed

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .pausedActor:
            LocalizedStringResource("Paused by you.", comment: "Why a connection was stopped: its actor is paused.")
        case .pausedAllAgents:
            LocalizedStringResource(
                "You paused all agents.",
                comment: "Why a connection was stopped: all agents are paused."
            )
        case .rule:
            LocalizedStringResource("A rule you set decided this.", comment: "Why a connection got its verdict.")
        case .grant:
            LocalizedStringResource(
                "You allowed it for a limited time.",
                comment: "Why a connection was allowed: a temporary allowance is still in effect."
            )
        case .watch:
            LocalizedStringResource(
                "Watch is on, so Sight only watched it.",
                comment: "Why a connection was let through: the mode is Watch, which watches and learns."
            )
        case .inScope:
            LocalizedStringResource("It's within its scope.", comment: "Why a connection was allowed.")
        case .inScopeNew:
            LocalizedStringResource(
                "Its scope covers anywhere, and this is new for it.",
                comment: "Why a connection was noted: its scope allows anywhere and this destination is new."
            )
        case .alwaysAsk:
            LocalizedStringResource(
                "It's on the Always ask list in its scope.",
                comment: "Why a connection was held. 'Always ask' is the name of a list in a scope."
            )
        case .never:
            LocalizedStringResource(
                "It's on the Never list in its scope.",
                comment: "Why a connection was stopped. 'Never' is the name of a list in a scope."
            )
        case .scored:
            LocalizedStringResource(
                "What Sight noticed about it decided this.",
                comment: "Why a connection got its verdict: the signals listed with it."
            )
        case .onNewNote:
            LocalizedStringResource(
                "It's new, and its scope says to note what's new.",
                comment: "Why a connection was noted: a scope's setting for something new."
            )
        case .onNewHold:
            LocalizedStringResource(
                "It's new, and its scope says to hold what's new.",
                comment: "Why a connection was held: a scope's setting for something new."
            )
        case .onNewStop:
            LocalizedStringResource(
                "It's new, and its scope says to stop what's new.",
                comment: "Why a connection was stopped: a scope's setting for something new."
            )
        case .onNewSetting:
            LocalizedStringResource(
                "It's new, and its scope has a setting for what's new.",
                comment: "Why a connection got its verdict: a scope's setting for something new."
            )
        case .noScope:
            LocalizedStringResource("It has no scope.", comment: "Why a connection got its verdict.")
        case .outerNamed:
            LocalizedStringResource(
                "\(first) started it, and its scope is stricter.",
                comment: "Why a connection got its verdict. The argument is the agent whose session started it."
            )
        case .outerNotNamed:
            LocalizedStringResource(
                "The agent that started it has a stricter scope.",
                comment: "Why a connection got its verdict: the agent whose session started the program is not named."
            )
        }
    }

    /// The words for a scope's setting for something new, by what the verdict became.
    static func onNew(_ verdict: Verdict) -> ReasonKey {
        switch verdict {
        case .note: .onNewNote
        case .hold: .onNewHold
        case .stop: .onNewStop
        case .pass: .onNewSetting
        }
    }
}
