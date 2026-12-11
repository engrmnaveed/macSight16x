// SPDX-License-Identifier: Apache-2.0

/// One reading of a sentence: its text, and where its lead and each of its names stand in it (the lead's rulings G1 and
/// G2 on M2-10). `Sentence.reading(_:)` gives one.
///
/// The ranges are found from how the sentence was put together (`NameMarker`), never by searching the text, so a name
/// that holds another name's text, the template's words or any character at all cannot move, widen, split or forge
/// one. They are in the order of the text. An address, a count, a size or a time is not a name and has no range.
///
/// Printing one gives a placeholder, as for the sentence.
public struct SentenceReading: Sendable, Hashable {
    /// Which of a sentence's two readings a reading is.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// For anything that cannot style a name apart: speech, copying, a log, a view that ignores the spans. Every
        /// observed name of more than one word that stands outside the package's brackets is inside the package's
        /// quotation marks. A word ends at a space: after cleaning, every run of white space in a name (any character
        /// with Unicode's White_Space property, line breaks, no-break and wide spaces among them, and the blank
        /// Braille pattern) is one U+0020, and a combining mark or a joiner after it is dropped (`SentenceName`, step
        /// 2), so a name of more than one word is one whose shown text holds a U+0020.
        case plain
        /// For a view that draws every name span in a style of its own, which no name can imitate. An observed name is
        /// inside the package's quotation marks only when it shows punctuation (`SentenceName`, step 7).
        case styled
    }

    /// Which reading this is.
    public let kind: Kind

    /// The whole sentence: the lead, one space and the body, or the body alone.
    public let text: String

    /// Where the lead stands in `text`, or `nil` when there is none.
    public let lead: Range<String.Index>?

    /// Where each name stands in `text`, in order.
    public let names: [NameSpan]

    /// Where the body starts in `text`.
    let bodyStart: String.Index

    /// Whether a name of the text this reading was made from is quoted in one reading and not in the other.
    let readingsDiffer: Bool

    /// The sentence after its lead, or the whole sentence when there is no lead.
    var body: String {
        String(text[bodyStart...])
    }

    /// The same reading under the other kind: what the other reading is when `readingsDiffer` is false.
    func relabeled(_ kind: Kind) -> SentenceReading {
        SentenceReading(kind: kind, text: text, lead: lead, names: names, bodyStart: bodyStart, readingsDiffer: false)
    }

    private init(
        kind: Kind,
        text: String,
        lead: Range<String.Index>?,
        names: [NameSpan],
        bodyStart: String.Index,
        readingsDiffer: Bool
    ) {
        self.kind = kind
        self.text = text
        self.lead = lead
        self.names = names
        self.bodyStart = bodyStart
        self.readingsDiffer = readingsDiffer
    }

    /// A reading of text the templates put together, with each name between the markers that say where it stands:
    /// the markers are taken out, the package's quotation marks put around each name this reading quotes, and the
    /// place of each name kept. Text that marks names wrongly (which the templates never make) still gives a reading
    /// with no marker in it.
    init(_ kind: Kind, lead: String?, marked: String) {
        var builder = Builder(kind: kind)
        if let lead {
            builder.append(lead)
            builder.append(" ")
        }
        let bodyOffset = builder.offset
        for scalar in marked.unicodeScalars {
            builder.read(scalar)
        }
        builder.close()
        let text = String(builder.scalars)
        let utf8 = text.utf8
        func index(_ offset: Int) -> String.Index {
            utf8.index(utf8.startIndex, offsetBy: offset)
        }
        self.kind = kind
        self.text = text
        self.lead = lead.map { index(0) ..< index($0.utf8.count) }
        bodyStart = index(bodyOffset)
        readingsDiffer = builder.spans.contains { $0.start.isQuotedInPlainText != $0.start.isQuotedInStyledText }
        names = builder.spans.map { span in
            NameSpan(
                range: index(span.range.lowerBound) ..< index(span.range.upperBound),
                slot: span.start.slot,
                isObserved: span.start.isObserved
            )
        }
    }
}

extension SentenceReading {
    /// A name the builder has read, by the UTF-8 offsets of its text, and what its start marker said.
    struct MarkedName {
        var range: Range<Int>
        let start: NameMarker.Start
        let isQuoted: Bool
    }

    /// Reads marked text into a reading's text, one scalar at a time, and keeps where each name stands.
    struct Builder {
        let kind: Kind
        var scalars = String.UnicodeScalarView()
        /// The UTF-8 length of `scalars`.
        var offset = 0
        var spans: [MarkedName] = []
        /// The name being read, between its start marker and its end.
        var open: MarkedName?
        /// The package's quotation marks, looked up when a name first needs them.
        var marks: (open: String, close: String)?

        init(kind: Kind) {
            self.kind = kind
        }

        mutating func append(_ text: String) {
            scalars.append(contentsOf: text.unicodeScalars)
            offset += text.utf8.count
        }

        /// One scalar of marked text: a marker opens or closes a name, anything else is the text.
        mutating func read(_ scalar: Unicode.Scalar) {
            guard NameMarker.isMarker(scalar) else {
                scalars.append(scalar)
                offset += scalar.utf8.count
                return
            }
            close()
            guard let start = NameMarker.Start(scalar) else { return }
            let quoted = kind == .plain ? start.isQuotedInPlainText : start.isQuotedInStyledText
            if quoted {
                let pair = marks ?? NameMarker.quotationMarks()
                marks = pair
                append(pair.open)
            }
            open = MarkedName(range: offset ..< offset, start: start, isQuoted: quoted)
        }

        /// Ends the name being read, if any, where the text has come to.
        mutating func close() {
            guard var name = open else { return }
            name.range = name.range.lowerBound ..< offset
            spans.append(name)
            open = nil
            if name.isQuoted, let marks {
                append(marks.close)
            }
        }
    }
}

extension SentenceReading: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The reading is never printed.
    public var description: String {
        "<sentence reading>"
    }

    /// A fixed placeholder. The reading is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the reading.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
