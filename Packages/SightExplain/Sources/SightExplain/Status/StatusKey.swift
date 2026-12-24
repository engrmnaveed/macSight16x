// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the status sentences (copy guide §4) and of their second lines (`WordsKey` says how they are looked
/// up). "Vitals are live." and "This Mac is offline." are `GlanceStatusText`'s, and "Stopped 1 connection from …" is
/// `SentenceKey`'s, each one key wherever it is shown.
///
/// Words from the guide or a frame say so; the rest are proposals, listed in `docs/engineering/views.md` §12.7.
enum StatusKey: WordsKey {
    /// "All quiet." (§4, Calm).
    case allQuiet
    /// "Sight can't tell right now if all is quiet." Proposal: in place of "All quiet." while a fact it rests on is
    /// not known, a gap is current or a stream was not read through now.
    case cannotTellIfQuiet
    /// "2 agents working." (§4, Calm, agents active; A3).
    case agentsWorking
    /// "1 agent working." (F1, Glance, Very little).
    case agentWorking
    /// "2 agents are working." (B1, B2).
    case agentsAreWorking
    /// "1 agent is working." (F3, Agents, Very little).
    case agentIsWorking
    /// "2 agents running." Proposal: in place of "2 agents working." where connections are only looked at now and then.
    /// The window's "2 agents are running." is `AgentStatusKey`'s.
    case agentsRunning
    /// "1 agent running." Proposal, as above.
    case agentRunning
    /// "Nothing new since 09:40." (B1).
    case nothingNewSince
    /// "Busy:", the lead of the busy sentence (§4, Busy).
    case busyLead
    /// "Claude Code is using most of the CPU." (§4, Busy).
    case usingMostOfTheCPU
    /// "3 things to review when you have a minute." (§4, Review waiting).
    case thingsToReview
    /// "1 thing to review when you have a minute." Proposal.
    case thingToReview
    /// "One thing needs you now." (§4, Held; "One" in words, ruling C3).
    case oneThingNeedsYou
    /// "2 things need you now." Proposal (ruling C3).
    case thingsNeedYou
    /// "Claude Code is held." (B2).
    case isHeld
    /// "Agents are paused." (§4, Paused).
    case agentsPaused
    /// "Protection is off." (§4, Protection off; A6b).
    case protectionOff
    /// "Sight is only showing vitals." (§4, Protection off; A6b).
    case onlyShowingVitals
    /// "Network protection stopped unexpectedly." (§4, Failure).
    case protectionFailed
    /// "It stopped at 10:01, 1 min ago." (C6).
    case stoppedAtAgo
    /// "It stopped at 08:01.", "It stopped yesterday at 23:58." Proposal: more than an hour ago.
    case stoppedWhen
    /// "Vitals are still live." (C6).
    case stillLive
    /// Two sentences of a second line, one after the other (B1, B2, C6).
    case twoSentences

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .allQuiet:
            LocalizedStringResource("All quiet.", comment: "Status sentence: nothing needs the person.")
        case .cannotTellIfQuiet:
            LocalizedStringResource(
                "Sight can't tell right now if all is quiet.",
                comment: "Status sentence in place of 'All quiet.' while something it rests on could not be read."
            )
        case .agentsWorking:
            LocalizedStringResource(
                "\(first) agents working.",
                comment: "Glance's short second line: how many agents are working. The argument is the count."
            )
        case .agentWorking:
            LocalizedStringResource(
                "\(first) agent working.",
                comment: "Glance's short second line: one agent is working. The argument is 1."
            )
        case .agentsAreWorking:
            LocalizedStringResource(
                "\(first) agents are working.",
                comment: "The window's second line: how many agents are working. The argument is the count."
            )
        case .agentIsWorking:
            LocalizedStringResource(
                "\(first) agent is working.",
                comment: "The window's second line: one agent is working. The argument is 1."
            )
        case .agentsRunning:
            LocalizedStringResource(
                "\(first) agents running.",
                comment: "Glance's short second line: agents run, and Sight can't see if they work. Argument: a count."
            )
        case .agentRunning:
            LocalizedStringResource(
                "\(first) agent running.",
                comment: "Glance's short second line: one agent runs, and Sight can't see if it works. Argument: 1."
            )
        case .nothingNewSince:
            LocalizedStringResource(
                "Nothing new since \(first).",
                comment: "The window's second line: nothing new since a time. The argument is a time, such as 09:40."
            )
        case .busyLead:
            LocalizedStringResource("Busy:", comment: "The lead of the status sentence while the Mac is busy.")
        case .usingMostOfTheCPU:
            LocalizedStringResource(
                "\(first) is using most of the CPU.",
                comment: "Status sentence after 'Busy:'. The argument is the app or agent."
            )
        case .thingsToReview:
            LocalizedStringResource(
                "\(first) things to review when you have a minute.",
                comment: "Status sentence: things wait in review. The argument is the count."
            )
        case .thingToReview:
            LocalizedStringResource(
                "\(first) thing to review when you have a minute.",
                comment: "Status sentence: one thing waits in review. The argument is 1."
            )
        case .oneThingNeedsYou:
            LocalizedStringResource("One thing needs you now.", comment: "Status sentence: one connection is held.")
        case .thingsNeedYou:
            LocalizedStringResource(
                "\(first) things need you now.",
                comment: "Status sentence: connections are held. The argument is the count, 2 or more."
            )
        case .isHeld:
            LocalizedStringResource(
                "\(first) is held.",
                comment: "The window's second line: whose connection is held. The argument is the app or agent."
            )
        case .agentsPaused:
            LocalizedStringResource("Agents are paused.", comment: "Status sentence: the person paused agents.")
        case .protectionOff:
            LocalizedStringResource("Protection is off.", comment: "Status sentence: the person turned protection off.")
        case .onlyShowingVitals:
            LocalizedStringResource(
                "Sight is only showing vitals.",
                comment: "Second line while protection is off."
            )
        case .protectionFailed:
            LocalizedStringResource(
                "Network protection stopped unexpectedly.",
                comment: "Status sentence: network protection stopped when no one asked it to."
            )
        case .stoppedAtAgo:
            LocalizedStringResource(
                "It stopped at \(first), \(second).",
                comment: "When network protection stopped. Args: a clock time, then how long ago ('1 min ago')."
            )
        case .stoppedWhen:
            LocalizedStringResource(
                "It stopped \(first).",
                comment: "When network protection stopped, over an hour ago. Argument: 'at 08:01', 'yesterday at …'."
            )
        case .stillLive:
            LocalizedStringResource(
                "Vitals are still live.",
                comment: "Second line while network protection is not running: the vitals still are."
            )
        case .twoSentences:
            LocalizedStringResource(
                "\(first) \(second)",
                comment: "Two sentences of a status's second line, one after the other."
            )
        }
    }
}
