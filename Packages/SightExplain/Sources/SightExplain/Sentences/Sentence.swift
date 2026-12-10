// SPDX-License-Identifier: Apache-2.0

/// A sentence a template made from typed parts: what the interface shows and VoiceOver reads.
///
/// There is no public way to make one. Each template is a static function on this type that takes names only as
/// `SentenceName`, numbers only through `SightFormatter`, and looks its words up by one key (`SentenceKey`), so no
/// caller can put raw text into a sentence. The text is plain: never `AttributedString(localized:)` or Markdown, which
/// would read a name's characters as markup.
///
/// It is not `Codable`, for the same reason: decoding would make a sentence from any text. Printing it gives a
/// placeholder, because it holds names read from outside the product; its words are reached through `text`, `lead`
/// and `body`.
public struct Sentence: Sendable, Hashable {
    /// The word and colon the timeline styles apart, such as "New:", "Held:" or "Stopped:", or `nil` when there is
    /// none.
    public let lead: String?

    /// The sentence after its lead, or the whole sentence when there is no lead.
    public let body: String

    /// The whole sentence: the lead, one space and the body, or the body alone.
    public var text: String {
        guard let lead else { return body }
        return lead + " " + body
    }

    init(lead: String? = nil, body: String) {
        self.lead = lead
        self.body = body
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
