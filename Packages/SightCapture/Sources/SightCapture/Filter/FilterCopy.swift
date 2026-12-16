// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The keys "Copy as filter" writes an observed name with.
public enum FilterCopyKey: String, Sendable, Hashable, CaseIterable {
    /// `actor:`.
    case actor
    /// `process:`.
    case process
    /// `session:`.
    case session
    /// `rule:`.
    case rule
    /// `host:`.
    case host
}

/// Why "Copy as filter" gives no text for a name. Each case is fixed text and carries nothing of the name.
public enum FilterCopyRefusal: Error, Sendable, Hashable, CaseIterable {
    /// The name is empty.
    case empty
    /// Sight kept only part of the name, so no filter can say exactly what it was.
    case cut
    /// The name is longer than `FilterLimits.valueBytes`.
    case tooLong
}

public extension Filter {
    /// "Copy as filter": text that parses to one term of `key` whose value is exactly `value`, scalar by scalar
    /// (filter-language.md §8). The value is always quoted, `"` and `\` escaped and every hidden character written as
    /// `\u{…}`, so the name can add no syntax and cannot be shown in an order other than its own. A quoted value
    /// matches exactly, capitals included; a host by the host rule when it is a host name. A name that was cut, or is
    /// over the value limit, is refused, never cut.
    static func copiedText(_ key: FilterCopyKey, _ value: ObservedString) throws(FilterCopyRefusal) -> String {
        try FilterCopy.text(key, Array(value.untrusted.unicodeScalars), isCut: value.isTruncated)
    }
}

enum FilterCopy {
    static func text(_ key: FilterCopyKey, _ value: [Unicode.Scalar], isCut: Bool) throws(FilterCopyRefusal) -> String {
        guard !isCut else { throw .cut }
        guard !value.isEmpty else { throw .empty }
        guard value.reduce(0, { $0 + UTF8.width($1) }) <= FilterLimits.valueBytes else { throw .tooLong }
        let term: FilterTerm = switch key {
        case .actor: .actor(.exact(value))
        case .process: .process(.exact(value))
        case .session: .session(.exact(value))
        case .rule: .rule(.exact(value))
        case .host: .host(.quoted(value))
        }
        return FilterPrinter.text(term)
    }
}
