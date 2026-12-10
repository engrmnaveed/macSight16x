// SPDX-License-Identifier: Apache-2.0

/// The rules of a public suffix list, indexed so that a lookup tries each suffix of a host once.
///
/// One table maps a rule's encoded name to what it is: a plain rule, the base of a wildcard, or an exception, in which
/// section. The names' bytes are kept in one buffer and the table's keys are slices of it.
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

        static let rules: Kinds = [.icannRule, .privateRule]
        static let wildcards: Kinds = [.icannWildcard, .privateWildcard]
        static let exceptions: Kinds = [.icannException, .privateException]

        /// The kinds a lookup in `sections` takes notice of.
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
        self.table = table
        ruleCount = rules.count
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
        let bytes = host.bytes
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

    /// The index in the host's bytes where its suffix of `labels` labels starts. `labels` is 1 to the host's count.
    static func start(ofLast labels: Int, in host: HostName) -> Int {
        let bytes = host.bytes
        var seen = 0
        var index = bytes.count
        while index > 0 {
            index -= 1
            if bytes[index] == NameBytes.dot {
                seen += 1
                if seen == labels {
                    return index + 1
                }
            }
        }
        return 0
    }
}
