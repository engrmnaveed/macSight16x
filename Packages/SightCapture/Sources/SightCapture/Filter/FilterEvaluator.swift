// SPDX-License-Identifier: Apache-2.0

/// A filter made ready to be put to many records. Make it once for a filter, then ask it about each record: the work
/// of each term is linear in its value and in the names it reads (filter-language.md §11.6).
///
/// A filter for connections is meant for connections, and one for packets for packets. A key the record's kind does
/// not have is not known for it.
public struct FilterEvaluator: Sendable {
    private let root: FilterTest?

    /// Prepares a filter.
    public init(_ filter: Filter) {
        root = filter.root.map { FilterTest($0) }
    }

    /// What the filter says of a record. The empty filter says yes to every one.
    public func answer(for record: some FilterFacts) -> FilterAnswer {
        root?.answer(for: record) ?? .yes
    }

    /// Counts records by what the filter says of them.
    public func count(_ records: some Sequence<some FilterFacts>) -> FilterCount {
        var count = FilterCount()
        for record in records {
            count.add(answer(for: record))
        }
        return count
    }
}

/// How many records a filter matches, does not match, and cannot be checked against. The three are never joined:
/// "13 of 2,318 connections" leaves a person to think that the rest do not match.
public struct FilterCount: Sendable, Hashable {
    /// Records the filter matches.
    public private(set) var matching: Int

    /// Records it does not match.
    public private(set) var notMatching: Int

    /// Records of which too little is known to say.
    public private(set) var notKnown: Int

    /// Makes a count, of no records unless said otherwise.
    public init(matching: Int = 0, notMatching: Int = 0, notKnown: Int = 0) {
        self.matching = matching
        self.notMatching = notMatching
        self.notKnown = notKnown
    }

    /// Every record counted.
    public var total: Int {
        matching + notMatching + notKnown
    }

    /// Counts one more record, for a caller that reads its records a page at a time or stops when no longer needed.
    public mutating func add(_ answer: FilterAnswer) {
        switch answer {
        case .yes: matching += 1
        case .no: notMatching += 1
        case .notKnown: notKnown += 1
        }
    }
}

extension FilterEvaluator: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. A filter may hold observed names, so nothing of it is printed.
    public var description: String {
        "<filter evaluator>"
    }

    /// A fixed placeholder. Nothing of the filter is printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print the filter's text.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
