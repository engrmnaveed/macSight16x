// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a flowing line at 1×, and at 16× with the tool beside the actor (`WordsKey` says how they are looked
/// up), for a line whose every connection was seen to be opened on this Mac. A line with one that was not takes
/// `NeutralKey`'s words where these say who reached whom. The lead "New:" is apart (`ConnectionPhrase`), so the
/// timeline can style it; the ongoing form is `SentenceKey.isTalkingTo`, made before these.
///
/// Words from the copy guide or the owner say so; the rest are proposals, listed for the guide.
enum FlowingKey: WordsKey {
    /// "Claude Code was last seen talking to Anthropic 4 min ago.": an open connection Sight has not seen lately
    /// (architecture §16.8), with when as the formatter's timestamp gives it (`WhenPhrase`). Proposal (plan part 5;
    /// the lead's ruling R7 on M2-10).
    case lastSeenTalkingTo
    /// "Claude Code contacted Toolchain telemetry for the first time.", after "New:" (copy guide §3, New).
    case contactedForTheFirstTime
    /// "a tool Claude Code ran (npx) contacted Toolchain telemetry for the first time.", after "New:" (§8, 09:26).
    case toolContactedForTheFirstTime
    /// "A tool Claude Code ran (npx) contacted Toolchain telemetry." (§3, Through a helper).
    case toolContacted
    /// "Claude Code downloaded 38 MB from npm." (§3, Burst, in the owner's words of 10 December 2026).
    case downloadedFrom
    /// "Claude Code sent 2.1 MB to GitHub." (§3, Sent / received).
    case sentTo
    /// "Cursor received 4.1 MB from GitHub." (§8, 09:58).
    case receivedFrom
    /// "Claude Code sent 1.2 MB to GitHub and received 3.4 MB.": both directions, the smaller at least a tenth of the
    /// larger. Proposal (plan part 3).
    case sentToAndReceived
    /// "Claude Code made 3 connections to GitHub. Nothing was sent or received.", or "made a connection" for one.
    /// Proposal (the lead's ruling R5 on M2-10).
    case madeConnections
    /// "Claude Code talked to GitHub.": no amount is known. Proposal (plan part 3); "OpenClaw talked to Gmail and
    /// Telegram." is the owner's (§8, 03:10). "Talked to" is the guide's plain word for any connection (§1), so it says
    /// nothing of who opened it.
    case talkedTo

    func resource(_ first: String, _ second: String, _ third: String, _ fourth: String) -> LocalizedStringResource {
        switch self {
        case .lastSeenTalkingTo:
            LocalizedStringResource(
                "\(first) was last seen talking to \(second) \(third).",
                comment: "An open connection not seen lately (1×). Args: the actor, the service, when ('4 min ago')."
            )
        case .contactedForTheFirstTime:
            LocalizedStringResource(
                "\(first) contacted \(second) for the first time.",
                comment: "After 'New:'. A first contact (1×). Args: the actor, the service."
            )
        case .toolContactedForTheFirstTime:
            LocalizedStringResource(
                "a tool \(first) ran (\(second)) contacted \(third) for the first time.",
                comment: "After 'New:'. A first contact by a tool an agent ran (1×). Args: agent, tool, service."
            )
        case .toolContacted:
            LocalizedStringResource(
                "A tool \(first) ran (\(second)) contacted \(third).",
                comment: "A tool an agent ran contacted a service (1×). Args: the agent, the tool, the service."
            )
        case .downloadedFrom:
            LocalizedStringResource(
                "\(first) downloaded \(second) from \(third).",
                comment: "Downloads from a package registry (1×). Args: the actor, a size, the registry."
            )
        case .sentTo:
            LocalizedStringResource("\(first) sent \(second) to \(third).", comment: "Args: actor, size, service.")
        case .receivedFrom:
            LocalizedStringResource(
                "\(first) received \(second) from \(third).",
                comment: "Args: actor, size, service."
            )
        case .sentToAndReceived:
            LocalizedStringResource(
                "\(first) sent \(second) to \(third) and received \(fourth).",
                comment: "Data sent and received (1×). Args: the actor, a size, the service, a size."
            )
        case .madeConnections:
            LocalizedStringResource(
                "\(first) made \(second) to \(third). Nothing was sent or received.",
                comment: "Connections that carried nothing (1×). Args: the actor, a count ('3 connections'), where."
            )
        case .talkedTo:
            LocalizedStringResource(
                "\(first) talked to \(second).",
                comment: "Connections with no amount known (1×). Args: the actor, one or more services."
            )
        }
    }
}
