// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The neutral words of a line at 1×, and at 16× with the tool beside the actor (`WordsKey` says how they are looked
/// up): for a burst with any connection not known to be opened on this Mac (`Burst.notKnownOutbound`), which is never
/// worded with a verb that says who reached whom, "contacted", "made a connection to", "tried to reach", "downloaded
/// from", "sent to" or "received from" (the lead's ruling R3 on M2-10). They say only that the two were connected,
/// with the guide's plain word for a connection, "talked to" (§1), or "had a connection with" where nothing may have
/// passed, and what moved. The words for a burst known to be inbound are a follow-up.
///
/// The ongoing, last-seen and "talked to" forms are already neutral (`SentenceKey.isTalkingTo`,
/// `FlowingKey.lastSeenTalkingTo`, `FlowingKey.talkedTo`), and so are a hold's answers (`AnswerKey`). All of these are
/// proposals, listed for the guide.
enum NeutralKey: WordsKey {
    /// "OpenClaw talked to 192.168.1.20 for the first time.", after "New:".
    case talkedToForTheFirstTime
    /// "a tool Claude Code ran (npx) talked to GitHub for the first time.", after "New:".
    case toolTalkedToForTheFirstTime
    /// "A tool Claude Code ran (npx) talked to GitHub."
    case toolTalkedTo
    /// "OpenClaw talked to 192.168.1.20 and sent 2.1 MB.": the larger direction alone.
    case talkedToAndSent
    /// "OpenClaw talked to 192.168.1.20 and received 4.1 MB.": the larger direction alone, a registry's too.
    case talkedToAndReceived
    /// "OpenClaw talked to 192.168.1.20, sent 1.2 MB, and received 3.4 MB.", in the series of the guide's session
    /// summary.
    case talkedToSentAndReceived
    /// "OpenClaw had 3 connections with 192.168.1.20. Nothing was sent or received."
    case hadNothingSentOrReceived
    /// "Codex had a connection with an address Sight doesn't recognize (203.0.113.42).", after "Stopped:".
    case had
    /// "OpenClaw had a connection with 192.168.1.20 and tried to send 1.2 MB.", after "Held:" or "Stopped:", or at 16×
    /// before what Sight did with it.
    case hadAndTriedToSend

    func resource(_ first: String, _ second: String, _ third: String, _ fourth: String) -> LocalizedStringResource {
        switch self {
        case .talkedToForTheFirstTime:
            LocalizedStringResource(
                "\(first) talked to \(second) for the first time.",
                comment: "After 'New:'. A first connection, whoever opened it (1×). Args: the actor, where."
            )
        case .toolTalkedToForTheFirstTime:
            LocalizedStringResource(
                "a tool \(first) ran (\(second)) talked to \(third) for the first time.",
                comment: "After 'New:'. A tool an agent ran, whoever opened the connection. Args: agent, tool, where."
            )
        case .toolTalkedTo:
            LocalizedStringResource(
                "A tool \(first) ran (\(second)) talked to \(third).",
                comment: "A tool an agent ran had connections, whoever opened them. Args: agent, tool, where."
            )
        case .talkedToAndSent:
            LocalizedStringResource(
                "\(first) talked to \(second) and sent \(third).",
                comment: "Connections, whoever opened them, that sent data (1×). Args: the actor, where, a size."
            )
        case .talkedToAndReceived:
            LocalizedStringResource(
                "\(first) talked to \(second) and received \(third).",
                comment: "Connections, whoever opened them, that received data (1×). Args: the actor, where, a size."
            )
        case .talkedToSentAndReceived:
            LocalizedStringResource(
                "\(first) talked to \(second), sent \(third), and received \(fourth).",
                comment: "Data both ways, whoever opened the connections (1×). Args: actor, where, size, size."
            )
        case .hadNothingSentOrReceived:
            LocalizedStringResource(
                "\(first) had \(second) with \(third). Nothing was sent or received.",
                comment: "Connections, whoever opened them, that carried nothing. Args: actor, '3 connections', where."
            )
        case .had:
            LocalizedStringResource(
                "\(first) had \(second) with \(third).",
                comment: "After 'Stopped:'. Connections, whoever opened them. Args: the actor, 'a connection', where."
            )
        case .hadAndTriedToSend:
            LocalizedStringResource(
                "\(first) had \(second) with \(third) and tried to send \(fourth).",
                comment: "A held connection, whoever opened it. Args: the actor, a count, where, a size or 'data'."
            )
        }
    }
}
