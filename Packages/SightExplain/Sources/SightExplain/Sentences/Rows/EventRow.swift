// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The words of the 4× row of an event that is not a connection (B4): a session start, or the read of a file that a
/// person keeps secret. Made once, off any actor, for a view to draw as they are, as a `ConnectionRow` is.
///
/// It has what such an event has and no more:
/// - **Actor:** the agent a session start names (`Subject.agentPhrase`: its own name, marked or quoted as a reading
///   quotes it), or the actor of a read as the read's sentence names it (`Subject.actorPhrase`: a program left over
///   from a session is never the agent).
/// - **What happened:** the pattern's phrase at 4× ("Started working in acme-api", or "Started in acme-api" where the
///   day's verb says no more; "Read your AWS credentials file"), exactly `Sentence.sessionStart` and
///   `Sentence.sensitiveRead` at 4×.
/// - **Sentence:** the pattern at 1×, which the detail strip says first.
/// - **Who:** the strip's Who: the actor, then the project of a session start ("Claude Code · acme-api") when it is
///   known; a read has no project, so its Who is the actor alone.
/// - **Destination, Sent and Received:** "—". An event that is not a connection went nowhere and moved nothing, so
///   none of the three is a value, and none is shown as 0 or "Not known".
/// - **Verdict:** "Not a connection".
///
/// A thing read is named by its kind and nothing else (hard rule 5): no path, no file name. Every name has its span in
/// both readings, as in a sentence, so a view styles each name and never searches the text. Printing one gives a
/// placeholder.
public struct EventRow: Sendable, Hashable {
    /// The Actor column.
    public let actor: Sentence

    /// What the Actor column calls the actor, which picks its mark: the agent of a session start, and the actor of a
    /// read as `Subject.shownKind` has it.
    public let kind: Subject.Kind

    /// The What happened column: the pattern's phrase at 4×.
    public let what: Sentence

    /// The detail strip's sentence: the pattern at 1×.
    public let sentence: Sentence

    /// The detail strip's Who.
    public let who: Sentence

    /// The Destination column: "—", with no name in it.
    public let destination: Sentence

    /// What the Sent and Received columns hold: "—".
    public let amount: String

    /// The Verdict column's word: always "Not a connection".
    public let verdict: VerdictWord

    /// The row of a session start, by the verb its day takes (`TimelineCoverage.verb`).
    public init(_ start: SessionStart, verb: ConnectionVerb, context: SentenceContext) {
        let agent = start.subject.agentPhrase(atStart: true, context: context)
        actor = Sentence(body: agent)
        kind = start.subject.ownKind
        what = Sentence.sessionStart(start, verb: verb, depth: .detail, context: context)
        sentence = Sentence.sessionStart(start, verb: verb, depth: .glance, context: context)
        who = Sentence(body: Self.whoText(agent, project: start.project, context: context))
        destination = Sentence(body: RowKey.noValue.text())
        amount = RowKey.noValue.text()
        verdict = .notAConnection
    }

    /// The row of the read of a thing a person keeps secret.
    public init(_ read: SensitiveRead, context: SentenceContext) {
        let actor = read.subject.actorPhrase(atStart: true, tool: nil, context: context)
        self.actor = Sentence(body: actor)
        kind = read.subject.shownKind
        what = Sentence.sensitiveRead(read, depth: .detail, context: context)
        sentence = Sentence.sensitiveRead(read, depth: .glance, context: context)
        who = Sentence(body: actor)
        destination = Sentence(body: RowKey.noValue.text())
        amount = RowKey.noValue.text()
        verdict = .notAConnection
    }

    /// The actor, then the session's project when it is known and has a readable name, as Who says it for a
    /// connection ("Claude Code · acme-api"); the actor alone otherwise.
    private static func whoText(
        _ actor: String,
        project: Observed<ObservedString>,
        context: SentenceContext
    ) -> String {
        guard case let .known(text) = project else { return actor }
        let name = SentenceName(observed: text, reserved: context.reserved)
        guard let placed = name.placed(.project, bracketed: false) else { return actor }
        return RowKey.whoInProject.text(actor, placed)
    }
}

extension EventRow: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The words are never printed.
    public var description: String {
        "<event row>"
    }

    /// A fixed placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a row does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
