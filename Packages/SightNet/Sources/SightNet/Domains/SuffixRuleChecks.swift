// SPDX-License-Identifier: Apache-2.0

/// The rules of the public suffix list's format that no single line shows: repeats, and exceptions against wildcards.
enum SuffixRuleChecks {
    /// Refuses rules that repeat or contradict each other.
    static func checkAgainstEachOther(_ rules: [SuffixRule]) throws(PublicSuffixRefusal) {
        // A plain rule and an exception for one name are the same name said two ways; a wildcard is apart.
        var names: Set<[UInt8]> = []
        var wildcards: [[UInt8]: SuffixRule.Section] = [:]
        var exceptions: Set<[UInt8]> = []
        for rule in rules {
            switch rule.kind {
            case .plain, .exception:
                guard names.insert(rule.name).inserted else { throw .repeatedRule }
            case .wildcard:
                guard wildcards.updateValue(rule.section, forKey: rule.name) == nil else { throw .repeatedRule }
            }
            if rule.kind == .exception {
                exceptions.insert(rule.name)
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
        wildcards: [[UInt8]: SuffixRule.Section],
        exceptions: Set<[UInt8]>
    ) throws(PublicSuffixRefusal) {
        // The parser gave every exception two labels at least, so it has a dot.
        guard let dot = rule.name.firstIndex(of: NameBytes.dot) else { throw .badException }
        let parent = rule.name[(dot + 1)...]
        guard wildcards[Array(parent)] == rule.section else { throw .exceptionWithoutWildcard }
        var rest = parent
        while !rest.isEmpty {
            guard !exceptions.contains(Array(rest)) else { throw .nestedException }
            guard let next = rest.firstIndex(of: NameBytes.dot) else { break }
            rest = rest[(next + 1)...]
        }
    }
}
