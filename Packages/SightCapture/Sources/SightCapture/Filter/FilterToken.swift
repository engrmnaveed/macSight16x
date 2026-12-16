// SPDX-License-Identifier: Apache-2.0

/// One token of filter text and where it is, in scalars.
struct FilterToken {
    enum Kind {
        /// `(`.
        case open
        /// `)`.
        case close
        /// A bare word with no colon: a keyword or plain text.
        case word([Unicode.Scalar])
        /// Plain text in quotes, its escapes read, never empty.
        case quoted([Unicode.Scalar])
        /// A key, a relation and a value, written with nothing between them.
        case keyed(FilterKeyedToken)
    }

    let kind: Kind
    let range: Range<Int>
}

/// A key, its relation and its value, as written: `sent:>1MB`, `actor:"Claude Code"`.
struct FilterKeyedToken {
    /// The key, already known to belong to the subject.
    let key: FilterKey
    /// The relation; `equal` when none is written.
    let relation: FilterRelation
    /// Where the relation is written; empty, at the value's start, when none is.
    let relationRange: Range<Int>
    /// The value's scalars: as written when bare, with the escapes read when quoted. Never empty.
    let value: [Unicode.Scalar]
    /// Whether the value was written in quotes.
    let isQuoted: Bool
    /// Where the value is written, its quotes included.
    let valueRange: Range<Int>
}
