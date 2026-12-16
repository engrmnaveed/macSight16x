// SPDX-License-Identifier: Apache-2.0

/// The words and values of one burst's row in the 4× table (B4), made once, off any actor, for a view to draw as
/// they are: the Destination, Sent, Received and Verdict cells and the detail strip's fields. The row's time, its
/// Actor column (`Sentence.connectionActor(_:context:)`) and its phrase (`Sentence.connection(_:at:depth:context:)`
/// at 4×) are made by the connection templates.
///
/// Every name in a cell is placed as in a sentence, with its span in both readings (`Sentence.reading(_:)`), so the
/// view draws each name in its own style and never searches the text; sizes and counts come from the context's
/// formatter. Printing a row gives placeholders.
public struct ConnectionRow: Sendable, Hashable {
    /// Where the connections went.
    public let destination: DestinationCell

    /// What the policy did with them.
    public let verdict: VerdictWord

    /// What they sent.
    public let sent: AmountCell

    /// What they received.
    public let received: AmountCell

    /// The detail strip's fields.
    public let detail: DetailFields

    /// The row of a burst, or `nil` for a flowing or stopped burst left with no connection, which has no row.
    /// `session` is the start of the burst's session, if the caller has it, for the project in Who.
    public init?(_ burst: Burst, session: SessionStart?, context: SentenceContext) {
        guard let verdict = VerdictWord(burst) else { return nil }
        self.verdict = verdict
        destination = DestinationCell(burst, context: context)
        sent = .sent(burst, formatter: context.formatter)
        received = .received(burst, formatter: context.formatter)
        detail = DetailFields(burst, session: session, context: context)
    }
}
