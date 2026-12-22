// SPDX-License-Identifier: Apache-2.0

public extension Filter {
    /// Where some of the filter's terms stand in a text of it, from the first one's start to the last one's end, for
    /// the field to mark. Terms are counted from 0 in the order they are written. `nil` for no terms, for terms the
    /// filter does not have, and when `text` is not a text of this filter.
    func range(ofTerms terms: Range<Int>, in text: String) -> Range<String.Index>? {
        guard !terms.isEmpty, let read = try? FilterParser.read(text, for: subject), read.filter == self,
              read.terms.indices.contains(terms.lowerBound), read.terms.indices.contains(terms.upperBound - 1)
        else { return nil }
        let scalars = text.unicodeScalars
        let start = scalars.index(scalars.startIndex, offsetBy: read.terms[terms.lowerBound].lowerBound)
        let end = scalars.index(scalars.startIndex, offsetBy: read.terms[terms.upperBound - 1].upperBound)
        return start ..< end
    }

    /// How many terms it has.
    internal var termCount: Int {
        root?.termCount ?? 0
    }
}

private extension FilterNode {
    var termCount: Int {
        switch self {
        case .term: 1
        case let .not(part): part.termCount
        case let .all(parts), let .any(parts): parts.reduce(0) { $0 + $1.termCount }
        }
    }
}
