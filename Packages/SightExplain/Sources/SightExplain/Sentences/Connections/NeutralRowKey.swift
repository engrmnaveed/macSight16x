// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The neutral phrases of a line at 4×, beside the actor's name in its row (`WordsKey` says how they are looked up):
/// for a burst with any connection not known to be opened on this Mac (`NeutralKey` says why). The ongoing, last-seen
/// and "talked to" rows are already neutral, and so are a held line's ("Tried to send 1.2 MB, …" names no destination)
/// and "Exchanged data with …". All are proposals, listed for the guide.
enum NeutralRowKey: WordsKey {
    /// "Talked to 192.168.1.20 for the first time".
    case talkedToForTheFirstTime
    /// "A tool it ran (npx) talked to GitHub for the first time".
    case toolTalkedToForTheFirstTime
    /// "A tool it ran (npx) talked to GitHub".
    case toolTalkedTo
    /// "Talked to GitHub and sent data".
    case talkedToAndSentData
    /// "Talked to GitHub and received data".
    case talkedToAndReceivedData
    /// "Had 3 connections with GitHub, nothing sent or received".
    case hadNothingSentOrReceived
    /// "Had a connection with an address": a stop for a reason with no words yet.
    case had
    /// "Had a connection with an address outside its scope".
    case hadOutsideScope

    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .talkedToForTheFirstTime:
            LocalizedStringResource(
                "Talked to \(first) for the first time",
                comment: "Row (4×). A first connection, whoever opened it. The argument is where."
            )
        case .toolTalkedToForTheFirstTime:
            LocalizedStringResource(
                "A tool it ran (\(first)) talked to \(second) for the first time",
                comment: "Row (4×). A tool the agent ran, a first connection, whoever opened it. Args: tool, where."
            )
        case .toolTalkedTo:
            LocalizedStringResource(
                "A tool it ran (\(first)) talked to \(second)",
                comment: "Row (4×). A tool the agent ran, whoever opened its connections. Args: the tool, where."
            )
        case .talkedToAndSentData:
            LocalizedStringResource(
                "Talked to \(first) and sent data",
                comment: "Row (4×). Connections, whoever opened them, that sent data. The argument is where."
            )
        case .talkedToAndReceivedData:
            LocalizedStringResource(
                "Talked to \(first) and received data",
                comment: "Row (4×). Connections, whoever opened them, that received data. The argument is where."
            )
        case .hadNothingSentOrReceived:
            LocalizedStringResource(
                "Had \(first) with \(second), nothing sent or received",
                comment: "Row (4×). Connections that carried nothing, whoever opened them. Args: a count, where."
            )
        case .had:
            LocalizedStringResource(
                "Had \(first) with \(second)",
                comment: "Row (4×), stopped. Connections, whoever opened them. Args: 'a connection', where."
            )
        case .hadOutsideScope:
            LocalizedStringResource(
                "Had \(first) with \(second) outside its scope",
                comment: "Row (4×), stopped by its scope, whoever opened it. Args: 'a connection', where."
            )
        }
    }
}
