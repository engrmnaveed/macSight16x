// SPDX-License-Identifier: Apache-2.0

/// Everything the connection inspector shows of one connection without capture, in words (B10): the path diagram, the
/// one-sentence summary and the facts. It is made once, off any actor, for a view to draw as it is.
public struct InspectorContent: Sendable, Hashable {
    /// What kind of actor the inspector's words say made the connection, for the chip beside its name ("Agent"), or
    /// `nil` for another account's connection, of which nothing is said but whose it is. A program left over from an
    /// agent's session, or one that only looks like part of macOS, is a program, whatever the subject's own kind.
    public let actorKind: Subject.Kind?

    /// Whether the category reads "Unrecognized", for the dashed circle beside it, so that a view never compares the
    /// word. False for another account's connection and for a destination that is not kept, which are not looked up.
    public let isUnrecognized: Bool

    /// The path diagram.
    public let path: InspectorPath

    /// What happened, in a sentence: the 16× sentence every line has. For another account's connection it names
    /// neither the program nor what it did, only whose it is.
    public let summary: Sentence

    /// The facts.
    public let fields: InspectorFields

    /// What the inspector says of a connection as it stands at `watermark`, or `nil` if the connection makes no line.
    ///
    /// `gaps` are the gaps in observing known by then, as the grouper that makes the rows is given them: what Sight
    /// last saw of a connection before one is not said of it now, and what it counted across one is "at least". They
    /// have no default, so that no caller leaves them out unawares. One of the process stream changes nothing.
    public init?(
        _ inspection: ConnectionInspection,
        gaps: [StreamGap],
        at watermark: Watermark,
        context: SentenceContext
    ) {
        guard let wording = InspectorWording(inspection, gaps: gaps, at: watermark, context: context),
              let path = InspectorPath(wording),
              let sentence = Sentence.connection(wording.burst, at: watermark, depth: .inspect, context: context)
        else { return nil }
        actorKind = wording.isAnotherAccounts ? nil : wording.kind
        isUnrecognized = wording.isUnrecognized
        self.path = path
        summary = wording.anotherAccountSummary ?? sentence
        fields = InspectorFields(wording)
    }
}

private extension InspectorWording {
    /// The summary of another account's connection, which says what is shown of it: its address and how much it
    /// carried, or how much alone where its address is not kept. `nil` for the person's own.
    var anotherAccountSummary: Sentence? {
        guard isAnotherAccounts else { return nil }
        let key: InspectorKey = isNotKept ? .anotherAccountNotKeptSummary : .anotherAccountSummary
        return Sentence(body: key.text())
    }
}
