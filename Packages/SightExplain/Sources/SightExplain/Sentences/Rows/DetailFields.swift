// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The fields of the detail strip a selected 4× row opens (B4): Who, Account, Tool, Host, Port and First seen. The
/// strip's sentence is the row's 1× sentence, and its Sent, Received and Verdict are the row's cells.
///
/// - **Who:** the actor as the row's Actor column names it (`Sentence.connectionActor(_:context:)`), then the project
///   of its session when the caller passes that session's start and the project is known: "Claude Code · acme-api".
///   A start of another session, or of another actor, is not read.
/// - **Tool:** the program that made the connections when it is not the actor's own, the first with how many others
///   ("npx", "npx and 1 more"); how many connections went through programs counted and not named, when none is named
///   ("Not named · 3 connections"); "Not known" when no program is known and none was counted; `nil` only when the
///   actor's own program made them all. A tool's name that reads as another's reads "A program named …", as an
///   actor's does.
/// - **Host:** the Destination cell's host or address (`DestinationCell.detail`); `nil` when the destination is not
///   kept.
/// - **First seen:** "New · first seen 09:26" for the actor's first contact, at the time the line was first seen;
///   "Seen before" when it is known not to be one; "Not kept" when the destination is not kept; "Not known" otherwise,
///   as always for another account's connection, which tells nothing of a first contact. It carries which of the four
///   it is beside its text (`FirstSeenField.Kind`).
/// - **Port:** the port of the burst's far end (`Burst.remote`, the opening record's) through the formatter ("443"),
///   when it is known; `nil` when it is not (as for a destination not kept), or when it cannot be right (0). Never
///   "0". B4's
///   "443 · encrypted" is not made: no burst carries a TLS fact, and a port says nothing of encryption. This Mac's
///   port, which its destination holds, is the port when the records gave none.
/// - **Account:** "Another account on this Mac" for a connection another account's program made (`../decisions.md`
///   #62 a), the same words the Destination cell says it in; `nil` for the person's own.
public struct DetailFields: Sendable, Hashable {
    /// Who made the connections, and where it works.
    public let who: Sentence

    /// Whose account the program runs as, when it is another account's; `nil` for the person's own.
    public let account: Sentence?

    /// The program that made them, or `nil` when it was the actor's own.
    public let tool: Sentence?

    /// Where they went, as the Destination cell shows it beneath its title.
    public let host: Sentence?

    /// The port on the far end as the formatter writes it, or `nil` when there is none to show.
    public let port: String?

    /// Whether the line is the actor's first contact, and when.
    public let firstSeen: FirstSeenField

    /// The fields of a burst's row. `session` is the start of the burst's session, if the caller has it.
    public init(_ burst: Burst, session: SessionStart?, context: SentenceContext) {
        who = Sentence(body: Self.who(burst, session: session, context: context))
        account = burst.subject.account == .another ? Sentence(body: RowKey.anotherAccount.text()) : nil
        tool = Self.tool(burst.tools, context: context)
        host = DestinationCell(burst, context: context).detail
        port = Self.port(burst, formatter: context.formatter)
        firstSeen = FirstSeenField(burst, formatter: context.formatter)
    }

    /// The port of the burst's far end through the formatter, or this Mac's from its destination where the opening
    /// record gave no far end, and `nil` where the formatter says the value cannot be a port.
    private static func port(_ burst: Burst, formatter: SightFormatter) -> String? {
        var known: UInt16?
        if case let .known(endpoint) = burst.remote {
            known = endpoint.port
        } else if case let .thisMac(_, port) = burst.destination.naming, case let .known(port) = port {
            known = port
        }
        guard let known else { return nil }
        let text = formatter.port(Int(known))
        return text == SightFormatter.placeholder ? nil : text
    }

    private static func who(_ burst: Burst, session: SessionStart?, context: SentenceContext) -> String {
        let actor = ConnectionWording(burst: burst, context: context, verb: .talking).actorAlone(atStart: true)
        guard let session, let id = session.subject.session, id == burst.subject.session,
              session.subject.id == burst.subject.id,
              case let .known(project) = session.project,
              let placed = SentenceName(observed: project, reserved: context.reserved).placed(
                  .project,
                  bracketed: false
              )
        else { return actor }
        return RowKey.whoInProject.text(actor, placed)
    }

    private static func tool(_ tools: Burst.Tools, context: SentenceContext) -> Sentence? {
        guard let first = tools.named.first else {
            if tools.namedLeftOut > 0 {
                let key = Plural.key(for: tools.namedLeftOut, one: RowKey.toolNotNamed, other: .toolNotNamedPlural)
                return Sentence(body: key.text(context.formatter.count(tools.namedLeftOut)))
            }
            return tools.notKnown > 0 ? Sentence(body: RowKey.notKnown.text()) : nil
        }
        let name = SentenceName(observed: first, reserved: context.reserved).actorPhrase(atStart: true, slot: .tool)
        return Sentence(body: RowList.text(
            name,
            others: tools.named.count - 1,
            someOnlyCounted: tools.namedLeftOut > 0,
            formatter: context.formatter
        ))
    }
}
