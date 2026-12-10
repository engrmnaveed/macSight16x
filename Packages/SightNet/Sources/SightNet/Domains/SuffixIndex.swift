// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rules of a public suffix list, indexed so that a lookup tries each suffix of a host once.
///
/// One table maps a rule's encoded name to what it is: a plain rule, the base of a wildcard, or an exception, in which
/// section. It also marks every name with a public suffix beneath it, so that the knowledge base can refuse such a name
/// as a service's own domain with one lookup. The names' bytes are kept in one buffer and the table's keys are slices
/// of it.
struct SuffixIndex: Sendable {
    /// What one name is in the list. A name can be a plain rule and a wildcard base at once (`ck` and `*.ck` could
    /// both be listed), so these are bits.
    struct Kinds: OptionSet, Sendable, Hashable {
        let rawValue: UInt8

        static let icannRule = Kinds(rawValue: 1 << 0)
        static let privateRule = Kinds(rawValue: 1 << 1)
        static let icannWildcard = Kinds(rawValue: 1 << 2)
        static let privateWildcard = Kinds(rawValue: 1 << 3)
        static let icannException = Kinds(rawValue: 1 << 4)
        static let privateException = Kinds(rawValue: 1 << 5)
        /// A name with a public suffix beneath it, in either section: a plain rule or an exception is under it, or a
        /// wildcard's base is the name or under it. It is no rule, and no lookup of a host's suffix takes notice of it.
        static let suffixBeneath = Kinds(rawValue: 1 << 6)

        static let rules: Kinds = [.icannRule, .privateRule]
        static let wildcards: Kinds = [.icannWildcard, .privateWildcard]
        static let exceptions: Kinds = [.icannException, .privateException]

        /// The kinds a lookup in `sections` takes notice of. `suffixBeneath` is never one of them.
        static func used(by sections: PublicSuffixSections) -> Kinds {
            switch sections {
            case .icann: [.icannRule, .icannWildcard, .icannException]
            case .icannAndPrivate: [
                    .icannRule,
                    .icannWildcard,
                    .icannException,
                    .privateRule,
                    .privateWildcard,
                    .privateException,
                ]
            }
        }

        init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        init(_ rule: SuffixRule) {
            let isICANN = rule.section == .icannDomains
            switch rule.kind {
            case .plain: self = isICANN ? .icannRule : .privateRule
            case .wildcard: self = isICANN ? .icannWildcard : .privateWildcard
            case .exception: self = isICANN ? .icannException : .privateException
            }
        }
    }

    /// A name's bytes, compared and hashed byte for byte. A lookup makes one from a slice of the host's own bytes,
    /// so it allocates nothing.
    struct Key: Hashable, Sendable {
        let bytes: ArraySlice<UInt8>

        static func == (lhs: Key, rhs: Key) -> Bool {
            lhs.bytes.elementsEqual(rhs.bytes)
        }

        func hash(into hasher: inout Hasher) {
            bytes.withUnsafeBytes { hasher.combine(bytes: $0) }
        }
    }

    private let table: [Key: Kinds]

    /// The number of rules indexed.
    let ruleCount: Int

    init(_ rules: [SuffixRule]) {
        var buffer: [UInt8] = []
        buffer.reserveCapacity(rules.reduce(0) { $0 + $1.name.count })
        var ranges: [Range<Int>] = []
        ranges.reserveCapacity(rules.count)
        for rule in rules {
            let start = buffer.count
            buffer += rule.name
            ranges.append(start ..< buffer.count)
        }
        // The buffer is complete before any slice is taken, so every key shares its storage.
        var table: [Key: Kinds] = [:]
        table.reserveCapacity(rules.count)
        for (rule, range) in zip(rules, ranges) {
            table[Key(bytes: buffer[range]), default: []].formUnion(Kinds(rule))
        }
        for (rule, range) in zip(rules, ranges) {
            Self.markSuffixBeneath(rule, buffer[range], in: &table)
        }
        self.table = table
        ruleCount = rules.count
    }

    /// Marks every name a rule puts a public suffix beneath: for a wildcard, its base and every name above it; for a
    /// plain rule or an exception, every name above it. The names are slices of the rule's own bytes, so no byte is
    /// copied. The walk up stops at the first name already marked, since every name above that one was marked with
    /// it: each name is marked once, and many rules under one long name cost one step each.
    private static func markSuffixBeneath(_ rule: SuffixRule, _ name: ArraySlice<UInt8>, in table: inout [Key: Kinds]) {
        var start = name.startIndex
        if rule.kind != .wildcard {
            guard let dot = name.firstIndex(of: NameBytes.dot) else { return }
            start = dot + 1
        }
        while table[Key(bytes: name[start...]), default: []].insert(.suffixBeneath).inserted,
              let dot = name[start...].firstIndex(of: NameBytes.dot)
        {
            start = dot + 1
        }
    }

    /// Whether a public suffix sits beneath the name, in either section: a plain rule or an exception is under it,
    /// or a wildcard's base is the name or under it. One lookup, which allocates nothing.
    func hasSuffixBeneath(_ name: HostName) -> Bool {
        table[Key(bytes: name.untrustedBytes[...])]?.contains(.suffixBeneath) ?? false
    }

    /// The number of labels in the host's public suffix, under the rules of `sections`: always at least one, and at
    /// most the host's own count.
    ///
    /// The publisher's algorithm ("Formal algorithm" on the list's Format page) in one pass over the host's suffixes,
    /// shortest first. A suffix that is an exception settles it: the reader allows no exception under another, so
    /// at most one matches, and it prevails (step 3) with its leftmost label removed (step 5). Otherwise the longest
    /// matching rule prevails (step 4): a plain rule matches the suffix equal to it, and a wildcard matches the
    /// suffix one label longer than its base, if the host has that label. With no match, the default rule `*`
    /// (step 2) gives one label.
    func publicSuffixLabels(of host: HostName, in sections: PublicSuffixSections) -> Int {
        let used = Kinds.used(by: sections)
        let bytes = host.untrustedBytes
        var longest = 1
        var labels = 0
        var start = bytes.count
        while start > 0 {
            // Move to the start of the next label to the left.
            start -= 1
            while start > 0, bytes[start - 1] != NameBytes.dot {
                start -= 1
            }
            labels += 1
            let kinds = (table[Key(bytes: bytes[start...])] ?? []).intersection(used)
            if !kinds.isDisjoint(with: .exceptions) {
                return labels - 1
            }
            if !kinds.isDisjoint(with: .rules) {
                longest = max(longest, labels)
            }
            // A wildcard matches only if the host has a label in front of its base.
            if start > 0, !kinds.isDisjoint(with: .wildcards) {
                longest = max(longest, labels + 1)
            }
            // Step over the dot.
            start -= 1
        }
        return longest
    }
}
