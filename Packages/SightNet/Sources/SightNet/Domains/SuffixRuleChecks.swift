// SPDX-License-Identifier: Apache-2.0

/// The rules of the public suffix list's format that no single line shows: repeats, and exceptions against wildcards.
enum SuffixRuleChecks {
    /// Refuses rules that repeat or contradict each other.
    ///
    /// Every name is looked up as a slice of a rule's own bytes (`SuffixIndex.Key`), so walking the labels of an
    /// exception's parent copies nothing.
    static func checkAgainstEachOther(_ rules: [SuffixRule]) throws(PublicSuffixRefusal) {
        // A plain rule and an exception for one name are the same name said two ways; a wildcard is apart.
        var names: Set<SuffixIndex.Key> = []
        var wildcards: [SuffixIndex.Key: SuffixRule.Section] = [:]
        var exceptions: Set<SuffixIndex.Key> = []
        for rule in rules {
            let name = SuffixIndex.Key(bytes: rule.name[...])
            switch rule.kind {
            case .plain, .exception:
                guard names.insert(name).inserted else { throw .repeatedRule }
            case .wildcard:
                guard wildcards.updateValue(rule.section, forKey: name) == nil else { throw .repeatedRule }
            }
            if rule.kind == .exception {
                exceptions.insert(name)
            }
        }
        for rule in rules where rule.kind == .exception {
            try check(exception: rule, wildcards: wildcards, exceptions: exceptions)
        }
    }

    /// An exception names one host under a wildcard of its own section, as `!pref.hokkaido.jp` under `*.hokkaido.jp`
    /// in the Format page's example, and is under no other exception: the page does not say which of two matching
    /// exceptions prevails.
    private static func check(
        exception rule: SuffixRule,
        wildcards: [SuffixIndex.Key: SuffixRule.Section],
        exceptions: Set<SuffixIndex.Key>
    ) throws(PublicSuffixRefusal) {
        // The parser gave every exception two labels at least, so it has a dot.
        guard let dot = rule.name.firstIndex(of: NameBytes.dot) else { throw .badException }
        let parent = rule.name[(dot + 1)...]
        guard wildcards[SuffixIndex.Key(bytes: parent)] == rule.section else { throw .exceptionWithoutWildcard }
        var rest = parent
        while !rest.isEmpty {
            guard !exceptions.contains(SuffixIndex.Key(bytes: rest)) else { throw .nestedException }
            guard let next = rest.firstIndex(of: NameBytes.dot) else { break }
            rest = rest[(next + 1)...]
        }
    }
}
