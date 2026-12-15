// SPDX-License-Identifier: Apache-2.0

/// A sentence a template made from typed parts: what the interface shows and VoiceOver reads.
///
/// There is no public way to make one. Each template is a static function on this type that takes names only as
/// `SentenceName`, numbers only through `SightFormatter`, and looks its words up by one key (`SentenceKey`), so no
/// caller can put raw text into a sentence. The text is plain: never `AttributedString(localized:)` or Markdown, which
/// would read a name's characters as markup.
///
/// **Two readings** (the lead's rulings G1 and G2 on M2-10). A sentence says where its names are, so that a view can
/// draw each name in a style no name can imitate, and it reads in two ways (`SentenceReading`):
/// - **plain**, the one `text`, `body` and `reading()` give: for anything that cannot style a name apart (speech,
///   copying, a log, a view that ignores the spans). Every observed name of more than one word that stands outside
///   the package's brackets is in the package's quotation marks, whatever its characters, so a name of more than one
///   word cannot pass its own words off as the sentence's (`docs/engineering/views.md` §12.2 states the limits).
/// - **styled**, which a caller must ask for (`reading(.styled)`): for a view that draws every name span in a style of
///   its own, from the tokens. Quotation marks stand only around an observed name that shows punctuation
///   (`SentenceName`, step 7), as the copy guide's sentences read.
///
/// It is not `Codable`, for the same reason: decoding would make a sentence from any text. Printing it gives a
/// placeholder, because it holds names read from outside the product; its words are reached through `text`, `lead`,
/// `body` and `reading(_:)`.
public struct Sentence: Sendable, Hashable {
    /// The word and colon the timeline styles apart, such as "New:", "Held:" or "Stopped:", or `nil` when there is
    /// none. It is the same in both readings.
    public let lead: String?

    /// The plain reading.
    let plain: SentenceReading

    /// The styled reading.
    let styled: SentenceReading

    /// The sentence after its lead, or the whole sentence when there is no lead, in the plain reading.
    public var body: String {
        plain.body
    }

    /// The whole sentence in the plain reading: the lead, one space and the body, or the body alone.
    public var text: String {
        plain.text
    }

    /// The sentence in one of its readings: the plain one unless the styled one is asked for.
    public func reading(_ kind: SentenceReading.Kind = .plain) -> SentenceReading {
        switch kind {
        case .plain: plain
        case .styled: styled
        }
    }

    /// A sentence from its lead and its body as the templates put it together, with each name between the markers
    /// that say where it stands (`NameMarker`).
    init(lead: String? = nil, body: String) {
        self.lead = lead
        plain = SentenceReading(.plain, lead: lead, marked: body)
        // The two readings differ only where a name is quoted in one and not in the other.
        styled = plain.readingsDiffer ? SentenceReading(.styled, lead: lead, marked: body) : plain.relabeled(.styled)
    }
}

extension Sentence: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The sentence is never printed.
    public var description: String {
        "<sentence>"
    }

    /// A fixed placeholder. The sentence is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the sentence.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
