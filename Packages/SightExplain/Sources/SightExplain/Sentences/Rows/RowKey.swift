// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of the 4× row's cells and of its detail strip (B4), apart from the row's phrase and its actor, which are
/// the connection templates' (`WordsKey` says how they are looked up).
///
/// Words from the copy guide or a frame say so; the rest are proposals, listed for the guide in
/// `docs/engineering/views.md` §13.7.
enum RowKey: WordsKey {
    // The verdict column.

    /// "In scope": the destination is in the actor's scope (copy guide §5, status words; B4).
    case inScope
    /// "Allowed": the guide's status of an app that has no scope (§5; B9, F4). Proposal: also any other pass, and a
    /// hold answered with Allow once, Allow for this session or Add to scope.
    case allowed
    /// "New": a first contact, noted and waiting in review (§5; B4).
    case new
    /// "Noted": noted and waiting in review, but not known to be a first contact. Proposal.
    case noted
    /// "Held": waiting for the person's decision (§5; A4, B2).
    case held
    /// "Held, answer not known": held, and the line closed with no answer known, where the 1× line says no answer
    /// either. Proposal, after the guide's "Held" and "Owner not known".
    case heldAnswerNotKnown
    /// "Stopped": stopped by a scope or a rule (§5; B4).
    case stopped
    /// "Stopped by you": held, then kept stopped by the person (§5; B9, B14, X5).
    case stoppedByYou
    /// "Not a connection": an event that is not a connection (§5; B4).
    case notAConnection
    /// "Seen only": nothing decided on the connections, since no filter ran or they are another account's. Proposal
    /// (the lead's ruling D15 on M2-11).
    case notDecided

    // The destination column.

    /// "Not recognized": a destination the knowledge base has no entry for (§5; B4).
    case notRecognized
    /// "Not named yet": an address where names are not covered at all. Proposal, after the sentences' "an address Sight
    /// can't name yet".
    case notNamedYet
    /// "A service with no readable name", where a service's name has nothing readable left. Proposal, after the
    /// sentences' "a service with no readable name".
    case noReadableService
    /// "This Mac": an address of this Mac (B4, its rows of a file read and a permission use).
    case thisMac
    /// "Another account on this Mac": a connection of another account's program, shown with its address alone.
    /// Proposal (`../decisions.md` #62 a; the lead's ruling D16 on M2-11).
    case anotherAccount
    /// "Not kept": where a browser connected, or a program that could not be told from one in time, and its first
    /// contact, which is not worked out (`../decisions.md` #98). Proposal, in the decision's own words.
    case notKept
    /// "api.github.com and 2 more": the first of several names, and how many others there were. Proposal.
    case andMore
    /// "api.github.com and at least 3 more": the same, where some were counted but not named. Proposal.
    case andAtLeastMore

    /// "—": what a cell that an event which is not a connection has no value for holds, in Destination, Sent and
    /// Received (B4's rows of a session start and a read).
    case noValue

    // The amount columns.

    /// "At least 1.2 MB": an amount that may be short of the whole. Proposal, after the sentences' "at least".
    case atLeast
    /// "Not known": an amount, a tool or a first contact Sight does not know. Proposal.
    case notKnown
    /// "Not known yet": an amount while a connection is still open. Proposal.
    case notKnownYet

    // The detail strip.

    /// "Claude Code · acme-api": who, and the project it works in (B4's Who; copy guide §8, "The hold, in full"). Also
    /// a project and how long its agent has run: "acme-api · 50 min" (B1).
    case whoInProject
    /// "New · first seen 09:26": a first contact, and when (copy guide §2, First seen at 4×; B4).
    case newFirstSeen
    /// "Seen before": Sight had seen the actor reach the destination before. Proposal.
    case seenBefore
    /// "Not named · 1 connection": the tool of a connection that was counted and not named. Proposal, after B4's
    /// "Installed 38 packages · 41 connections".
    case toolNotNamed
    /// "Not named · 3 connections": the tools of connections that were counted and not named. Proposal.
    case toolNotNamedPlural

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func resource(_ first: String, _ second: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .inScope:
            LocalizedStringResource("In scope", comment: "Verdict (4×): the destination is in the actor's scope.")
        case .allowed:
            LocalizedStringResource("Allowed", comment: "Verdict (4×): let through, not by a scope.")
        case .new:
            LocalizedStringResource("New", comment: "Verdict (4×): a first contact, noted and waiting in review.")
        case .noted:
            LocalizedStringResource("Noted", comment: "Verdict (4×): noted and waiting in review.")
        case .held:
            LocalizedStringResource("Held", comment: "Verdict (4×): waiting for the person's decision.")
        case .heldAnswerNotKnown:
            LocalizedStringResource(
                "Held, answer not known",
                comment: "Verdict (4×): held, and the line ended with no answer known."
            )
        case .stopped:
            LocalizedStringResource("Stopped", comment: "Verdict (4×): stopped by a scope or a rule.")
        case .stoppedByYou:
            LocalizedStringResource("Stopped by you", comment: "Verdict (4×): held, then kept stopped by the person.")
        case .notAConnection:
            LocalizedStringResource("Not a connection", comment: "Verdict (4×) of an event that is not a connection.")
        case .notDecided:
            LocalizedStringResource("Seen only", comment: "Verdict (4×): seen, and nothing decided on it.")
        case .notRecognized:
            LocalizedStringResource("Not recognized", comment: "Destination (4×) Sight has no entry for.")
        case .notNamedYet:
            LocalizedStringResource("Not named yet", comment: "Destination (4×) where names are not available at all.")
        case .noReadableService:
            LocalizedStringResource(
                "A service with no readable name",
                comment: "Destination (4×): a service whose name has nothing readable left."
            )
        case .thisMac:
            LocalizedStringResource("This Mac", comment: "Destination (4×): this Mac itself.")
        case .anotherAccount:
            LocalizedStringResource(
                "Another account on this Mac",
                comment: "Destination (4×) of a connection another account's program made; its address is beneath."
            )
        case .notKept:
            LocalizedStringResource(
                "Not kept",
                comment: "Destination or First seen (4×), not kept: a browser's, or that of a program that may be one."
            )
        case .noValue:
            LocalizedStringResource(
                "\u{2014}",
                comment: "A cell (4×) of an event that is not a connection, with no value: no destination, no amount."
            )
        case .andMore:
            LocalizedStringResource(
                "\(first) and \(second) more",
                comment: "A cell (4×) naming the first of several. Args: the first name, how many others."
            )
        case .andAtLeastMore:
            LocalizedStringResource(
                "\(first) and at least \(second) more",
                comment: "A cell (4×) naming the first of several, some only counted. Args: the name, how many others."
            )
        case .atLeast:
            LocalizedStringResource(
                "At least \(first)",
                comment: "An amount that may be short of the whole. The argument is '1.2 MB', '9 services' or a count."
            )
        case .notKnown:
            LocalizedStringResource("Not known", comment: "A cell (4×) whose value Sight does not know.")
        case .notKnownYet:
            LocalizedStringResource("Not known yet", comment: "Sent or Received (4×) while a connection is open.")
        case .whoInProject:
            LocalizedStringResource(
                "\(first) · \(second)",
                comment: "Two parts of a line: an actor, then its project; or a project, then a length ('50 min')."
            )
        case .newFirstSeen:
            LocalizedStringResource(
                "New · first seen \(first)",
                comment: "First seen (4× detail) of a first contact. The argument is a time, such as 09:26."
            )
        case .seenBefore:
            LocalizedStringResource("Seen before", comment: "First seen (4× detail): not a first contact.")
        case .toolNotNamed:
            LocalizedStringResource(
                "Not named · \(first) connection",
                comment: "Tool (4× detail): the tool of one connection, counted and not named. The argument is 1."
            )
        case .toolNotNamedPlural:
            LocalizedStringResource(
                "Not named · \(first) connections",
                comment: "Tool (4× detail): tools counted and not named. The argument is how many connections."
            )
        }
    }
}
