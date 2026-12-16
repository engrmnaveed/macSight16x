// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The fields of the detail strip a selected 4× row opens (B4): Who, Tool, Host and First seen. The strip's sentence is
/// the row's 1× sentence, and its Sent, Received and Verdict are the row's cells.
///
/// - **Who:** the actor as the row's Actor column names it (`Sentence.connectionActor(_:context:)`), then the project
///   of its session when the caller passes that session's start and the project is known: "Claude Code · acme-api".
///   A start of another session, or of another actor, is not read.
/// - **Tool:** the program that made the connections when it is not the actor's own, the first with how many others
///   ("npx", "npx and 1 more"); "Not known" when no program is known and none is named; `nil` when the actor's own
///   program made them all. A tool's name that reads as another's reads "A program named …", as an actor's does.
/// - **Host:** the Destination cell's host or address (`DestinationCell.detail`).
/// - **First seen:** "New · first seen 09:26" for the actor's first contact, at the time the line was first seen;
///   "Seen before" when it is known not to be one; "Not known" otherwise.
///
/// The Port field the frame draws is not made: a burst carries no port, and `SightCore` has no format for one.
public struct DetailFields: Sendable, Hashable {
    /// Who made the connections, and where it works.
    public let who: Sentence

    /// The program that made them, or `nil` when it was the actor's own.
    public let tool: Sentence?

    /// Where they went, as the Destination cell shows it beneath its title.
    public let host: Sentence?

    /// Whether the line is the actor's first contact, and when.
    public let firstSeen: String

    /// The fields of a burst's row. `session` is the start of the burst's session, if the caller has it.
    public init(_ burst: Burst, session: SessionStart?, context: SentenceContext) {
        who = Sentence(body: Self.who(burst, session: session, context: context))
        tool = Self.tool(burst.tools, context: context)
        host = DestinationCell(burst, context: context).detail
        firstSeen = switch burst.firstContact.forActor {
        case .known(true): RowKey.newFirstSeen.text(context.formatter.clockTime(burst.firstSighting.time))
        case .known(false): RowKey.seenBefore.text()
        case .unknown: RowKey.notKnown.text()
        }
    }

    private static func who(_ burst: Burst, session: SessionStart?, context: SentenceContext) -> String {
        let actor = ConnectionWording(burst: burst, context: context).actor(atStart: true)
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
