// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Why filter text does not parse, and where: the first problem met reading the text from the left. Every error has a
/// position, an offset and a length in Unicode scalars that lie within the text and cover at least one scalar. The
/// words shown for each reason are proposals, listed in filter-language.md §7.
public struct FilterError: Error, Sendable, Hashable {
    /// What is wrong. A reason carries no text from the filter except, for a hidden or reserved character, that one
    /// character; the text it is about is found by the position.
    public enum Reason: Sendable, Hashable {
        /// The text is over `FilterLimits.textBytes`, or its written form would be.
        case tooLong
        /// A term past `FilterLimits.terms`.
        case tooManyTerms
        /// A `(` or `not` past `FilterLimits.depth`.
        case tooDeep
        /// A value over `FilterLimits.valueBytes`.
        case valueTooLong
        /// A `*` past `FilterLimits.stars` in one value.
        case tooManyStars
        /// A character that cannot be seen, or that changes how text is shown, written raw. It may be written
        /// `\u{…}` inside quotes.
        case hiddenCharacter(Unicode.Scalar)
        /// A combining mark written raw with no character of its own value before it: at the start of a value, or
        /// after a star or an escape, where it would draw on the character before it. It may be written `\u{…}`.
        case markWithoutBase(Unicode.Scalar)
        /// A quote that is never closed.
        case unclosedQuote
        /// A backslash inside quotes followed by something other than `"`, `\` or `u`.
        case unknownEscape
        /// A `\u{…}` that is not one to six hex digits naming a Unicode scalar value.
        case badScalarEscape
        /// Text right after a closing quote, with no space between.
        case textAfterQuote
        /// A quote in the middle of a word.
        case quoteInsideWord
        /// A character kept for syntax, outside quotes where it means nothing: `& | ! = , \ < >`.
        case reserved(Unicode.Scalar)
        /// A `-` before a key, as some search boxes write "not".
        case dashForNot
        /// The text before a colon is not a key name: not ASCII letters, or nothing.
        case notAKeyName
        /// The text before a colon is no key, with the key it most likely means: always one that belongs to what the
        /// filter picks from.
        case unknownKey(suggestion: FilterKey?)
        /// A key that does not belong to what the filter picks from.
        case keyNotForSubject(FilterKey)
        /// A key with no value after it.
        case missingValue(FilterKey)
        /// Quotes with nothing between them.
        case emptyValue
        /// A comparison written apart from its key or without a colon: `sent > 1MB`, `sent:> 1MB`, `bytes>1MB`. Also a
        /// colon standing apart from its key, whatever the key: `sent :>1MB`, `actor : x`. Its range ends in the
        /// comparison's sign, or is the colon alone when that is all that is out of place, or is the whole term.
        case looseComparison(FilterKey)
        /// `<`, `<=`, `>` or `>=` after a key that is not compared that way.
        case operatorNotAllowed(FilterKey)
        /// `=` after a key, where its colon goes: `host=github.com`.
        case equalsForColon(FilterKey)
        /// A size or duration with a space before its unit, which would read as a number and a plain word:
        /// `sent:>1 MB`.
        case unitApart(FilterKey)
        /// Quotes around a value that is not text.
        case quotesNotAllowed(FilterKey)
        /// A value of stars only, which would match whatever is known: `has:` says that.
        case wildcardAlone(FilterKey)
        /// A `*` in plain text, where it would only be a star.
        case wildcardInPlainText
        /// A value the key cannot read.
        case badValue(FilterKey)
        /// A number past what the key takes.
        case outOfRange(FilterKey)
        /// A duration with no unit.
        case missingUnit
        /// An address after `host:`.
        case looksLikeAddress
        /// A port after an address.
        case addressWithPort
        /// An address with bits set past its prefix length, with the prefix it most likely means.
        case bitsPastPrefix(AddressPrefix)
        /// `and` or `or` with nothing to join before it.
        case nothingBefore(FilterKeyword)
        /// `and`, `or` or `not` with nothing after it.
        case nothingAfter(FilterKeyword)
        /// A `(` that is never closed.
        case unclosedParenthesis
        /// A `)` with no `(` before it.
        case unmatchedParenthesis
        /// Parentheses with nothing between them.
        case emptyParentheses
    }

    /// What is wrong.
    public let reason: Reason

    /// Where it starts, in Unicode scalars from the start of the text.
    public let offset: Int

    /// How many Unicode scalars it covers: at least one.
    public let length: Int

    init(_ reason: Reason, _ range: Range<Int>) {
        self.reason = reason
        offset = range.lowerBound
        length = range.count
    }

    /// The range of `text` the error covers, for the field to mark, or `nil` if `text` is not the text parsed.
    public func range(in text: String) -> Range<String.Index>? {
        let scalars = text.unicodeScalars
        guard let start = scalars.index(scalars.startIndex, offsetBy: offset, limitedBy: scalars.endIndex),
              let end = scalars.index(start, offsetBy: length, limitedBy: scalars.endIndex)
        else { return nil }
        return start ..< end
    }
}
