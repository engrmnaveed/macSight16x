// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words that stand in the hold prompt's sentences where a place, a list of ports or a scope's name goes
/// (`WordsKey` says how they are looked up). `notRecognized` and `morePorts` are the copy guide's words; the rest are
/// proposals, listed in `docs/engineering/views.md` §12.11.
///
/// The prompt's sentence gives no host in brackets, as a line in the timeline does (`ConnectionPhrase`), since the
/// Where row under it names the place.
enum HoldPhrase: WordsKey {
    /// "an address Sight doesn't recognize", inside a sentence.
    case notRecognized
    /// "An address Sight doesn't recognize", where a sentence starts.
    case notRecognizedAtStart
    /// "an address Sight can't see", inside a sentence: neither a name nor an address is known.
    case notSeen
    /// "An address Sight can't see", where a sentence starts.
    case notSeenAtStart
    /// "A program on this Mac", where a sentence starts.
    case programOnThisMacAtStart
    /// "What its session left running", where a sentence starts: the session's root has exited.
    case whatIsLeftAtStart

    /// "29 more", after ports listed.
    case morePorts
    /// "others Sight can't tell", after ports listed.
    case portsNotKnown

    /// "GitHub, with every address of its own,": a whole service.
    case wholeService
    /// "port 5432 on this Mac".
    case portOnThisMac
    /// "this Mac", inside a sentence.
    case thisMac
    /// "connections from 192.168.1.20", for a connection the other side opened.
    case connectionsFrom

    /// "Claude Code's scope".
    case scopeOf
    /// "its scope", for an actor whose name may not stand there (`Subject.scopeOwner`).
    case itsScope

    // swiftlint:disable:next cyclomatic_complexity
    func resource(_ first: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .notRecognized:
            LocalizedStringResource("an address Sight doesn't recognize", comment: "Where a held connection goes.")
        case .notRecognizedAtStart:
            LocalizedStringResource("An address Sight doesn't recognize", comment: "Starts a sentence.")
        case .notSeen:
            LocalizedStringResource("an address Sight can't see", comment: "Where a held connection goes.")
        case .notSeenAtStart:
            LocalizedStringResource("An address Sight can't see", comment: "Starts a sentence.")
        case .programOnThisMacAtStart:
            LocalizedStringResource("A program on this Mac", comment: "Starts a sentence.")
        case .whatIsLeftAtStart:
            LocalizedStringResource(
                "What its session left running",
                comment: "Starts '… keeps working.', when the agent itself has exited."
            )
        case .morePorts:
            LocalizedStringResource("\(first) more", comment: "The last of a list of ports. The argument is a count.")
        case .portsNotKnown:
            LocalizedStringResource("others Sight can't tell", comment: "The last of a list of ports.")
        case .wholeService:
            LocalizedStringResource(
                "\(first), with every address of its own,",
                comment: "What is added to a scope, inside a sentence. The argument is a service."
            )
        case .portOnThisMac:
            LocalizedStringResource(
                "port \(first) on this Mac",
                comment: "What is added to a scope, inside a sentence. The argument is a port's number."
            )
        case .thisMac:
            LocalizedStringResource("this Mac", comment: "This Mac itself, inside a sentence.")
        case .connectionsFrom:
            LocalizedStringResource(
                "connections from \(first)",
                comment: "What is added to a scope, inside a sentence. The argument is where they come from."
            )
        case .scopeOf:
            LocalizedStringResource("\(first)'s scope", comment: "Inside a sentence. The argument is an agent or app.")
        case .itsScope:
            LocalizedStringResource("its scope", comment: "Inside a sentence: the scope of the agent or app.")
        }
    }
}
