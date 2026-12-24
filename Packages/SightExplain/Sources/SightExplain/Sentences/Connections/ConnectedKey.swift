// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of a flowing line on a day whose sources see that a connection was open and no more
/// (`ConnectionVerb.connected`), at 1×, and at 16× with the tool beside the actor. `WordsKey` says how they are looked
/// up in a catalog.
///
/// They name a state, never an act: a program is or was connected to an address, and nothing says that anything went
/// over the connection, nor who opened it. A source that looks at intervals takes a side for the one that opened a
/// connection and does not see it (architecture §16.9), and a line never says who reached whom unless Sight saw it (the
/// lead's ruling R3 on M2-10, and the ruling on M2-13's Activity).
///
/// One that is not kept has no place to name, so its lines say "online", the guide's word for an app that connects.
/// All are proposals, listed for the guide.
enum ConnectedKey: WordsKey {
    /// "Claude Code is connected to 3 addresses."
    case isConnectedTo
    /// "Claude Code was connected to 13 addresses."
    case wasConnectedTo
    /// "Claude Code was last seen connected to 198.51.100.10 4 min ago.", after `FlowingKey.lastSeenTalkingTo`.
    case lastSeenConnectedTo
    /// "A tool Claude Code ran (npm) was connected to 4 addresses."
    case toolWasConnectedTo
    /// "Claude Code was connected to 198.51.100.10 for the first time.", after "New:".
    case wasConnectedToForTheFirstTime
    /// "a tool Claude Code ran (npx) was connected to 198.51.100.10 for the first time.", after "New:".
    case toolWasConnectedToForTheFirstTime
    /// "Safari is online."
    case isOnline
    /// "Safari was online."
    case wasOnline
    /// "Safari was last seen online 4 min ago."
    case lastSeenOnline
    /// "A tool Claude Code ran (curl) was online."
    case toolWasOnline

    func resource(_ first: String, _ second: String, _ third: String, _: String) -> LocalizedStringResource {
        switch self {
        case .isConnectedTo:
            LocalizedStringResource(
                "\(first) is connected to \(second).",
                comment: "An open connection, whoever opened it (1×). Args: the actor, an address or '3 addresses'."
            )
        case .wasConnectedTo:
            LocalizedStringResource(
                "\(first) was connected to \(second).",
                comment: "Connections that are over, whoever opened them (1×). Args: the actor, '13 addresses'."
            )
        case .lastSeenConnectedTo:
            LocalizedStringResource(
                "\(first) was last seen connected to \(second) \(third).",
                comment: "An open connection not seen lately (1×). Args: the actor, an address, when ('4 min ago')."
            )
        case .toolWasConnectedTo:
            LocalizedStringResource(
                "A tool \(first) ran (\(second)) was connected to \(third).",
                comment: "Connections of a tool an agent ran (1×). Args: the agent, the tool, '4 addresses'."
            )
        case .wasConnectedToForTheFirstTime:
            LocalizedStringResource(
                "\(first) was connected to \(second) for the first time.",
                comment: "After 'New:'. A first connection, whoever opened it (1×). Args: the actor, an address."
            )
        case .toolWasConnectedToForTheFirstTime:
            LocalizedStringResource(
                "a tool \(first) ran (\(second)) was connected to \(third) for the first time.",
                comment: "After 'New:'. A first connection of a tool an agent ran. Args: agent, tool, an address."
            )
        case .isOnline:
            LocalizedStringResource("\(first) is online.", comment: "Open, with no place kept (1×). Args: the actor.")
        case .wasOnline:
            LocalizedStringResource("\(first) was online.", comment: "Over, with no place kept (1×). Args: the actor.")
        case .lastSeenOnline:
            LocalizedStringResource(
                "\(first) was last seen online \(second).",
                comment: "An open connection not seen lately, when Sight doesn't keep where. Args: the actor, when."
            )
        case .toolWasOnline:
            LocalizedStringResource(
                "A tool \(first) ran (\(second)) was online.",
                comment: "Connections of a tool an agent ran, when Sight doesn't keep where. Args: agent, tool."
            )
        }
    }
}
