// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words on the hold prompt's controls, and what each answer does, under its label (C1; copy guide §5; `WordsKey`
/// says how they are looked up).
///
/// Words from the copy guide or C1 say so; the rest are proposals, listed in `docs/engineering/views.md` §12.11.
enum HoldAnswerKey: WordsKey {
    // MARK: Labels

    /// "Keep stopped" (copy guide §5).
    case keepStopped
    /// "Allow once" (copy guide §5).
    case allowOnce
    /// "Allow for this session" (copy guide §5).
    case allowForSession
    /// "Add to scope…" (C1): the link that opens the step.
    case addToScopeStep
    /// "Add to scope" (copy guide §5, Buttons): the button that adds it.
    case addToScope
    /// "Back" (copy guide §5, Back button): leaves the step with nothing added.
    case back
    /// "Pause Claude Code" (C1).
    case pause
    /// "Show details" (copy guide §5, Buttons).
    case showDetails
    /// "Hide details". Proposal.
    case hideDetails

    // MARK: What each does

    /// "Nothing leaves. Claude Code keeps working." (copy guide §5).
    case nothingLeaves
    /// "Nothing more leaves. Claude Code keeps working.", where something had left, or may have. Proposal.
    case nothingMoreLeaves
    /// "This upload goes through. The next one is held again." (copy guide §5).
    case uploadGoesThrough
    /// "This connection goes through. The next one is held again.", where no upload is known of. Proposal.
    case connectionGoesThrough
    /// "These 3 connections go through. The next one is held again." Proposal.
    case connectionsGoThrough
    /// "Allowed until Claude Code stops working in acme-api." (copy guide §5).
    case untilItStops
    /// "Allowed until this session of Claude Code ends.", with no project to name. Proposal.
    case untilSessionEnds
    /// "Allowed for what its session left running, for at most 24 hours.": the session's root has exited. Proposal.
    case forWhatIsLeft
    /// "Allows api.github.com until Claude Code stops working in acme-api.", where the sentence above names the whole
    /// service. Proposal.
    case hostUntilItStops
    /// "Allows api.github.com until this session of Claude Code ends." Proposal.
    case hostUntilSessionEnds
    /// "Allows api.github.com for what its session left running, for at most 24 hours." Proposal.
    case hostForWhatIsLeft

    /// "Adds files.drop.example to Claude Code's scope for acme-api." Proposal.
    case addsForProject
    /// "Adds files.drop.example to Claude Code's scope for this project.", for a project with no name to show.
    /// Proposal.
    case addsForThisProject
    /// "Adds files.drop.example to Claude Code's scope, for every project without a scope of its own.": the session's
    /// project is not known, so the entry joins the actor's default scope. Proposal.
    case addsForEveryProject
    /// "Adds files.drop.example to Zoom's scope.", for an actor that has no projects. Proposal.
    case adds
    /// "Adds news.example to Safari's scope. Sight keeps it there as your rule until you remove it.", for a browser,
    /// whose places are kept nowhere else. Proposal (policy-engine §6).
    case addsAndKeeps

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .keepStopped:
            LocalizedStringResource("Keep stopped", comment: "Button: an answer to a hold.")
        case .allowOnce:
            LocalizedStringResource("Allow once", comment: "Button: an answer to a hold.")
        case .allowForSession:
            LocalizedStringResource("Allow for this session", comment: "Button: an answer to a hold.")
        case .addToScopeStep:
            LocalizedStringResource("Add to scope…", comment: "Link: shows what would be added, before adding it.")
        case .addToScope:
            LocalizedStringResource("Add to scope", comment: "Button: an answer to a hold.")
        case .back:
            LocalizedStringResource("Back", comment: "Button: back to the answers, adding nothing.")
        case .pause:
            LocalizedStringResource("Pause \(first)", comment: "Button on a hold. The argument is an agent or app.")
        case .showDetails:
            LocalizedStringResource("Show details", comment: "Button on a hold.")
        case .hideDetails:
            LocalizedStringResource("Hide details", comment: "Button on a hold.")
        case .nothingLeaves:
            LocalizedStringResource(
                "Nothing leaves. \(first) keeps working.",
                comment: "What 'Keep stopped' does. The argument is the agent or app."
            )
        case .nothingMoreLeaves:
            LocalizedStringResource(
                "Nothing more leaves. \(first) keeps working.",
                comment: "What 'Keep stopped' does, when something may have left. The argument is the agent or app."
            )
        case .uploadGoesThrough:
            LocalizedStringResource(
                "This upload goes through. The next one is held again.",
                comment: "What 'Allow once' does."
            )
        case .connectionGoesThrough:
            LocalizedStringResource(
                "This connection goes through. The next one is held again.",
                comment: "What 'Allow once' does."
            )
        case .connectionsGoThrough:
            LocalizedStringResource(
                "These \(first) connections go through. The next one is held again.",
                comment: "What 'Allow once' does. The argument is a count (2 or more)."
            )
        case .untilItStops:
            LocalizedStringResource(
                "Allowed until \(first) stops working in \(second).",
                comment: "What 'Allow for this session' does. Args: the agent, the project."
            )
        case .untilSessionEnds:
            LocalizedStringResource(
                "Allowed until this session of \(first) ends.",
                comment: "What 'Allow for this session' does. The argument is the agent."
            )
        case .forWhatIsLeft:
            LocalizedStringResource(
                "Allowed for what its session left running, for at most 24 hours.",
                comment: "What 'Allow for this session' does, when the agent itself has exited."
            )
        case .hostUntilItStops:
            LocalizedStringResource(
                "Allows \(first) until \(second) stops working in \(third).",
                comment: "What 'Allow for this session' does. Args: a host, the agent, the project."
            )
        case .hostUntilSessionEnds:
            LocalizedStringResource(
                "Allows \(first) until this session of \(second) ends.",
                comment: "What 'Allow for this session' does. Args: a host, the agent."
            )
        case .hostForWhatIsLeft:
            LocalizedStringResource(
                "Allows \(first) for what its session left running, for at most 24 hours.",
                comment: "What 'Allow for this session' does, when the agent itself has exited. Arg: a host."
            )
        case .addsForProject:
            LocalizedStringResource(
                "Adds \(first) to \(second) for \(third).",
                comment: "What 'Add to scope' does. Args: a place, 'Claude Code's scope', the project."
            )
        case .addsForThisProject:
            LocalizedStringResource(
                "Adds \(first) to \(second) for this project.",
                comment: "What 'Add to scope' does. Args: a place, 'Claude Code's scope'."
            )
        case .addsForEveryProject:
            LocalizedStringResource(
                "Adds \(first) to \(second), for every project without a scope of its own.",
                comment: "What 'Add to scope' does, when the project is not known. Args: a place, 'its scope'."
            )
        case .adds:
            LocalizedStringResource(
                "Adds \(first) to \(second).",
                comment: "What 'Add to scope' does. Args: a place, 'Zoom's scope'."
            )
        case .addsAndKeeps:
            LocalizedStringResource(
                "Adds \(first) to \(second). Sight keeps it there as your rule until you remove it.",
                comment: "What 'Add to scope' does for a browser. Args: a place, 'Safari's scope'."
            )
        }
    }
}
