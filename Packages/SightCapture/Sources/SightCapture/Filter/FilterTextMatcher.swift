// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A text value made ready to be put to names. The work for one name is linear in the name and the value; no pattern
/// is built from either.
///
/// A name that was cut is longer than the part the record holds, by text nobody has. An answer is given from the part
/// only when it is the answer whatever the rest was (filter-language.md §11.3).
struct FilterTextMatcher: Sendable {
    private enum Form: Sendable {
        case exact(FilterPiece)
        case folded(FilterPiece)
        /// The text before the first star, between the stars, and after the last.
        case pattern(first: FilterPiece, middle: [FilterPiece], last: FilterPiece)
    }

    private let form: Form

    init(_ text: FilterText) {
        switch text {
        case let .exact(scalars):
            form = .exact(FilterPiece(scalars, folds: false))
        case let .folded(scalars):
            form = .folded(FilterPiece(scalars, folds: true))
        case let .pattern(pieces):
            // The parser gives two pieces or more, one on each side of each star.
            form = .pattern(
                first: FilterPiece(pieces.first ?? [], folds: true),
                middle: pieces.dropFirst().dropLast().map { FilterPiece($0, folds: true) },
                last: FilterPiece(pieces.last ?? [], folds: true)
            )
        }
    }

    /// Whether the value is the whole name, for a key.
    func matches(_ name: ObservedString) -> FilterAnswer {
        let utf8 = name.untrusted.utf8
        let text = utf8.span
        switch form {
        case let .exact(piece):
            // What a copied name was cut from is not known, so a quoted value is never judged against a cut one.
            guard !name.isTruncated else { return .notKnown }
            return FilterAnswer(piece.count == text.count && piece.isFound(at: 0, in: text))
        case let .folded(piece):
            guard !name.isTruncated else { return piece.starts(with: text) ? .notKnown : .no }
            return FilterAnswer(piece.count == text.count && piece.isFound(at: 0, in: text))
        case let .pattern(first, middle, last):
            guard first.isFound(at: 0, in: text) else {
                return name.isTruncated && first.starts(with: text) ? .notKnown : .no
            }
            guard !name.isTruncated else {
                // Only a pattern that ends with a star can be settled before the name's end is seen.
                return last.isEmpty && Self.areFound(middle, in: text, from: first.count, to: text.count)
                    ? .yes : .notKnown
            }
            let limit = text.count - last.count
            guard limit >= first.count, last.isFound(at: limit, in: text) else { return .no }
            return FilterAnswer(Self.areFound(middle, in: text, from: first.count, to: limit))
        }
    }

    /// Whether the value is found anywhere in the name, for plain text.
    func isFound(in name: ObservedString) -> FilterAnswer {
        let pieces = switch form {
        case let .exact(piece), let .folded(piece): [piece]
        case let .pattern(first, middle, last): [first] + middle + [last]
        }
        let utf8 = name.untrusted.utf8
        guard !Self.areFound(pieces, in: utf8.span, from: 0, to: utf8.count) else { return .yes }
        return name.isTruncated ? .notKnown : .no
    }

    /// Whether the pieces are in the text one after another between two positions. Taking the first place each fits
    /// leaves the most room for the next, so nothing is tried twice.
    private static func areFound(
        _ pieces: [FilterPiece],
        in text: Span<UInt8>,
        from start: Int,
        to limit: Int
    ) -> Bool {
        var position = start
        for piece in pieces {
            guard let end = piece.end(in: text, from: position, to: limit) else { return false }
            position = end
        }
        return true
    }
}
