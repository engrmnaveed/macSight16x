// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPolicy

/// The words of each reason code (`WordsKey` says how they are looked up), one key for each form: a whole sentence
/// that follows a verdict ("Stopped: … It's outside its scope.") or stands under it in the detail.
///
/// Lockdown's reason is `AnswerKey.outsideScope`, the copy guide's own (§3, Stopped), so it has no key here. Every
/// other sentence is a proposal, listed in `docs/engineering/views.md` §12.9. None says that Sight stopped, held or
/// protected anything: the verdict's line says what was done, and says nothing where nothing could (`DecisionKey`).
/// None says what a list does beyond where the connection was found, as policy-engine §3.1 asks: under a scope that
/// lets new destinations through, a Never entry on a name does not stop a program that avoids the name.
///
/// A sentence says "new" only where its input says the history it rests on is whole, and "may be new" otherwise; and it
/// says what a scope's setting acts on, which is newness only for `OnNew.note`. It says that a rule or a list covers
/// the connection only where that is certain, and "may" otherwise (`DecisionFacts.isConfirmed`).
enum ReasonKey: WordsKey {
    /// "You paused this agent." The argument is the actor by its kind (`NounKey.words(for:)`): "this agent", "this
    /// bot", "this app", "macOS" or "this program". Any actor can be paused.
    case pausedActor
    /// "You paused all agents."
    case pausedAllAgents
    /// "A rule you set decided this."
    case rule
    /// "A rule you set may cover it, and that decided this.", where nothing says for certain that it does.
    case ruleMayCover
    /// "You allowed it for a limited time."
    case grant
    /// "Watch is on, so Sight only watched it."
    case watch
    /// "It's within its scope."
    case inScope
    /// "Its scope covers anywhere, and this is new for it."
    case inScopeNew
    /// "Its scope covers anywhere, and this may be new for it.", where the history is not whole.
    case inScopeNewUnseen
    /// "It's on the Always ask list in its scope."
    case alwaysAsk
    /// "It may be on the Always ask list in its scope.", where nothing says for certain that it is.
    case alwaysAskMayCover
    /// "It's on the Never list in its scope."
    case never
    /// "It may be on the Never list in its scope.", where nothing says for certain that it is.
    case neverMayCover
    /// "What Sight noticed about it decided this."
    case scored
    /// "It's new, and its scope says to note what's new." The setting that is about newness.
    case onNewNote
    /// "It may be new, and its scope says to note what's new.", where the history is not whole.
    case onNewNoteUnseen
    /// "It's outside its scope, which says to note anything outside it, or more if the signals call for it."
    case onNewScored
    /// "It's outside its scope, which says to hold anything outside it."
    case onNewHold
    /// "It's outside its scope, which says to stop anything outside it."
    case onNewStop
    /// "Sight can't tell which address it goes to."
    case destinationNotKnown
    /// "It has no scope."
    case noScope
    /// "It belongs to another account on this Mac, so Sight only shows it."
    case otherAccount
    /// "It was started in a session of Claude Code, whose limits apply too." The argument is the agent, worded as
    /// every actor is (`SentenceName.actorPhrase`).
    case outerNamed
    /// "It was started in an agent's session, whose limits apply too."
    case outerAgent
    /// "It was started in a bot's session, whose limits apply too."
    case outerBot
    /// "It was started in another session, whose limits apply too.", where the enclosing actor is not given.
    case outerNotGiven

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .pausedActor:
            LocalizedStringResource(
                "You paused \(first).",
                comment: "Why a connection was stopped: its actor is paused. The argument is 'this agent', 'macOS', ..."
            )
        case .pausedAllAgents:
            LocalizedStringResource(
                "You paused all agents.",
                comment: "Why a connection was stopped: all agents are paused."
            )
        case .rule:
            LocalizedStringResource("A rule you set decided this.", comment: "Why a connection got its verdict.")
        case .ruleMayCover:
            LocalizedStringResource(
                "A rule you set may cover it, and that decided this.",
                comment: "Why a connection got its verdict, where Sight isn't certain that the rule covers it."
            )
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
                comment: "Why a connection got its verdict: its scope allows anywhere and this destination is new."
            )
        case .inScopeNewUnseen:
            LocalizedStringResource(
                "Its scope covers anywhere, and this may be new for it.",
                comment: "Why a connection got its verdict, where the history Sight keeps is not whole."
            )
        case .alwaysAsk:
            LocalizedStringResource(
                "It's on the Always ask list in its scope.",
                comment: "Why a connection was held. 'Always ask' is the name of a list in a scope."
            )
        case .alwaysAskMayCover:
            LocalizedStringResource(
                "It may be on the Always ask list in its scope.",
                comment: "Why a connection was held, where Sight isn't certain that the list has it."
            )
        case .never:
            LocalizedStringResource(
                "It's on the Never list in its scope.",
                comment: "Why a connection was stopped. 'Never' is the name of a list in a scope."
            )
        case .neverMayCover:
            LocalizedStringResource(
                "It may be on the Never list in its scope.",
                comment: "Why a connection was stopped, where Sight isn't certain that the list has it."
            )
        case .scored:
            LocalizedStringResource(
                "What Sight noticed about it decided this.",
                comment: "Why a connection got its verdict: the signals listed with it."
            )
        case .onNewNote:
            LocalizedStringResource(
                "It's new, and its scope says to note what's new.",
                comment: "Why a connection was noted: a scope's setting for something new, which is about newness."
            )
        case .onNewNoteUnseen:
            LocalizedStringResource(
                "It may be new, and its scope says to note what's new.",
                comment: "Why a connection was noted, where the history Sight keeps is not whole."
            )
        case .onNewScored:
            LocalizedStringResource(
                "It's outside its scope, which says to note anything outside it, or more if the signals call for it.",
                comment: "Why a connection got its verdict: a scope's setting for what is outside it."
            )
        case .onNewHold:
            LocalizedStringResource(
                "It's outside its scope, which says to hold anything outside it.",
                comment: "Why a connection was held: a scope's setting for what is outside it."
            )
        case .onNewStop:
            LocalizedStringResource(
                "It's outside its scope, which says to stop anything outside it.",
                comment: "Why a connection was stopped: a scope's setting for what is outside it."
            )
        case .destinationNotKnown:
            LocalizedStringResource(
                "Sight can't tell which address it goes to.",
                comment: "Why a connection was noted, held or stopped: its address is not known."
            )
        case .noScope:
            LocalizedStringResource("It has no scope.", comment: "Why a connection got its verdict.")
        case .otherAccount:
            LocalizedStringResource(
                "It belongs to another account on this Mac, so Sight only shows it.",
                comment: "Why a connection was allowed: another person's login on this Mac made it."
            )
        case .outerNamed:
            LocalizedStringResource(
                "It was started in a session of \(first), whose limits apply too.",
                comment: "Why a connection got its verdict. The argument is the agent whose session started it."
            )
        case .outerAgent:
            LocalizedStringResource(
                "It was started in an agent's session, whose limits apply too.",
                comment: "Why a connection got its verdict: the agent whose session started it is not named."
            )
        case .outerBot:
            LocalizedStringResource(
                "It was started in a bot's session, whose limits apply too.",
                comment: "Why a connection got its verdict: the bot whose session started it is not named."
            )
        case .outerNotGiven:
            LocalizedStringResource(
                "It was started in another session, whose limits apply too.",
                comment: "Why a connection got its verdict: the session that started it is not given."
            )
        }
    }

    /// The words for the floor of a scope's setting for something new, by the setting, and by how whole the history is
    /// where the setting is about newness.
    static func floor(_ setting: OnNew, history: DecisionFacts.History) -> ReasonKey {
        switch (setting, history) {
        case (.note, .whole): .onNewNote
        case (.note, .notWhole): .onNewNoteUnseen
        case (.scored, _): .onNewScored
        case (.hold, _): .onNewHold
        case (.stop, _): .onNewStop
        }
    }
}
