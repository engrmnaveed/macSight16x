// SPDX-License-Identifier: Apache-2.0

/// Everything the connection inspector shows of one connection without capture, in words (B10): the path diagram, the
/// one-sentence summary and the facts. It is made once, off any actor, for a view to draw as it is.
public struct InspectorContent: Sendable, Hashable {
    /// What kind of actor made the connection, for the chip beside its name ("Agent"), or `nil` for another account's
    /// connection, of which nothing is said but whose it is.
    public let actorKind: Subject.Kind?

    /// The path diagram.
    public let path: InspectorPath

    /// What happened, in a sentence: the 16× sentence every line has. For another account's connection it names
    /// neither the program nor what it did, only whose it is.
    public let summary: Sentence

    /// The facts.
    public let fields: InspectorFields

    /// What the inspector says of a connection as it stands at `watermark`, or `nil` if the connection makes no line.
    public init?(_ inspection: ConnectionInspection, at watermark: Watermark, context: SentenceContext) {
        guard let wording = InspectorWording(inspection, at: watermark, context: context),
              let path = InspectorPath(wording),
              let sentence = Sentence.connection(wording.burst, at: watermark, depth: .inspect, context: context)
        else { return nil }
        let isAnotherAccounts = wording.isAnotherAccounts
        actorKind = isAnotherAccounts ? nil : inspection.connection.subject.kind
        self.path = path
        summary = isAnotherAccounts ? Sentence(body: InspectorKey.anotherAccountSummary.text()) : sentence
        fields = InspectorFields(wording)
    }
}
