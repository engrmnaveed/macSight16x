// SPDX-License-Identifier: Apache-2.0

/// A filter: what the connections list (B5, X4) or a recording's packets (B11) show, parsed from the one filter
/// language (filter-language.md). The plain chips are filters too.
///
/// It is made only by parsing, so every filter keeps the limits and prints as text that parses back to it. Two filters
/// are the same (`==`) when they have the same subject and the same tree: `and` and `or` flattened and in written
/// order, text values of the same kind with the same scalars, numbers by value, hosts by their bytes, addresses by
/// their bytes and length. `a b` and `a and b` are the same filter; `a b` and `b a` are not.
public struct Filter: Sendable, Hashable {
    /// What the filter picks from.
    public let subject: FilterSubject

    /// The filter's tree, or `nil` for the empty filter, which every record matches.
    public let root: FilterNode?

    init(subject: FilterSubject, root: FilterNode?) {
        self.subject = subject
        self.root = root
    }

    /// Parses filter text for a subject, or throws the first problem met reading it from the left, with where it is.
    /// The work is linear in the text, which is refused past `FilterLimits.textBytes` before anything else is read.
    public init(parsing text: String, for subject: FilterSubject) throws(FilterError) {
        self = try FilterParser.parse(text, for: subject)
    }

    /// The filter written in its one form. Parsing it for the same subject gives this filter again.
    public var text: String {
        FilterPrinter.text(root)
    }
}

extension Filter: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. A filter may hold observed names, so its text is never printed this way.
    public var description: String {
        "<filter>"
    }

    /// A fixed placeholder. The text is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a filter does not print its text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
