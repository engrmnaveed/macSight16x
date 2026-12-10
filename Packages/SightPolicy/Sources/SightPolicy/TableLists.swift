// SPDX-License-Identifier: Apache-2.0

/// What the entries of each list and rule must say together, which the decoder checks and the compiler checks again on
/// what it made: the counts add up, each entry carries its list's verdict, each list is in order, no entry that lets
/// flows through is on a domain while the suffix list is not known, and each rule's entries are what its destination
/// names.
extension TableDecoding {
    /// The entries of one list of a scope, or of one rule.
    struct ListEntries {
        let verdict: Verdict
        let rule: TableRule?
        let names: ArraySlice<TableNameEntry>
        let addresses: ArraySlice<TableAddressEntry>
        let groups: ArraySlice<TableGroupEntry>
    }

    /// What breaks the meaning of the lists, apart from their counts, verdicts and order.
    enum ListFault: Equatable {
        /// A rule's entries are not what its destination names.
        case ruleNotOfItsTarget
        /// An entry that lets flows through is on a domain while the suffix list is not known.
        case passingDomainWithSuffixListNotKnown
    }

    /// Refuses scope and rule counts that do not add up to the entry sections' counts. Totals are in 64 bits: at most
    /// 8,192 lists and rules of at most 2^32 - 1 entries each, so no sum can overflow.
    static func checkEntryTotals(
        scopes: [TableScope],
        rules: [TableRule],
        names: Int,
        addresses: Int,
        groups: Int
    ) throws(TableRefusal) {
        let counts = scopes.flatMap(\.lists) + rules.map(\.counts)
        let totals = counts.reduce((0, 0, 0)) { sum, list in
            (sum.0 + Int(list.names), sum.1 + Int(list.addresses), sum.2 + Int(list.groups))
        }
        guard totals == (names, addresses, groups) else { throw .entryCountsWrong }
    }

    /// The entries of every list of every scope, then of every rule, which follow one another. Counts past the end of
    /// a section give a shorter slice, never a trap; the decoder has refused them already.
    static func lists(scopes: [TableScope], rules: [TableRule], entries: Entries) -> [ListEntries] {
        var start = (0, 0, 0)
        func take(_ counts: TableCounts, _ verdict: Verdict, _ rule: TableRule?) -> ListEntries {
            let end = (
                min(entries.names.count, start.0 + Int(counts.names)),
                min(entries.addresses.count, start.1 + Int(counts.addresses)),
                min(entries.groups.count, start.2 + Int(counts.groups))
            )
            defer { start = end }
            return ListEntries(
                verdict: verdict,
                rule: rule,
                names: entries.names[start.0 ..< end.0],
                addresses: entries.addresses[start.1 ..< end.1],
                groups: entries.groups[start.2 ..< end.2]
            )
        }
        var lists: [ListEntries] = []
        for scope in scopes {
            for (list, counts) in zip(ScopeList.allCases, scope.lists) {
                lists.append(take(counts, list.verdict, nil))
            }
        }
        for rule in rules {
            lists.append(take(rule.counts, rule.verdict, rule))
        }
        return lists
    }

    /// The counts must add up to each entry section exactly, each entry must carry its list's or rule's verdict, each
    /// list's entries must be in strictly ascending order, and the lists must mean what their form says.
    static func checkLists(
        scopes: [TableScope],
        rules: [TableRule],
        entries: Entries,
        suffixListNotKnown: Bool
    ) throws(TableRefusal) {
        try checkEntryTotals(
            scopes: scopes,
            rules: rules,
            names: entries.names.count,
            addresses: entries.addresses.count,
            groups: entries.groups.count
        )
        let lists = lists(scopes: scopes, rules: rules, entries: entries)
        for list in lists {
            try check(list.names, list.verdict, .nameEntries, \.terms, \.order)
            try check(list.addresses, list.verdict, .addressEntries, \.terms, \.order)
            try check(list.groups, list.verdict, .groupEntries, \.terms, \.order)
        }
        switch fault(in: lists, suffixListNotKnown: suffixListNotKnown) {
        case .ruleNotOfItsTarget: throw .ruleNotOfItsTarget
        case .passingDomainWithSuffixListNotKnown: throw .passingDomainWithSuffixListNotKnown
        case nil: break
        }
    }

    static func check<Entry>(
        _ entries: ArraySlice<Entry>,
        _ verdict: Verdict,
        _ section: TableSection,
        _ terms: KeyPath<Entry, TableEntryTerms>,
        _ order: KeyPath<Entry, TableOrder>
    ) throws(TableRefusal) {
        for entry in entries where entry[keyPath: terms].verdict != verdict {
            throw .entryNotOfItsList(section)
        }
        try ascending(section, entries.map { $0[keyPath: order] })
    }

    /// The first list that does not mean what its form says, if any.
    static func fault(in lists: [ListEntries], suffixListNotKnown: Bool) -> ListFault? {
        for list in lists {
            if suffixListNotKnown, EntryEffect(list.verdict) == .loosens,
               list.names.contains(where: { $0.kind == .domain })
            {
                return .passingDomainWithSuffixListNotKnown
            }
            if let rule = list.rule, !agrees(rule, list, suffixListNotKnown: suffixListNotKnown) {
                return .ruleNotOfItsTarget
            }
        }
        return nil
    }

    /// Whether a rule's entries are exactly what its destination compiles to: one entry of the target's kind, or for
    /// the agent's model provider any number of hosts, or for connected services none; all with one direction and
    /// one port range, as the rule's one destination has.
    private static func agrees(_ rule: TableRule, _ list: ListEntries, suffixListNotKnown: Bool) -> Bool {
        let terms = list.names.map(\.terms) + list.addresses.map(\.terms) + list.groups.map(\.terms)
        guard terms.allSatisfy({ $0.direction == terms.first?.direction && $0.ports == terms.first?.ports }) else {
            return false
        }
        let names = list.names.map(\.kind)
        let blocks = list.addresses.map(\.block)
        let groups = list.groups.map(\.kind)
        switch rule.target {
        case .host:
            return names == [.host] && blocks.isEmpty && groups.isEmpty
        case .domain:
            // While the suffix list is not known, a domain that lets flows through is held as an exact host.
            let kind: TableNameEntry.Kind = suffixListNotKnown && rule.verdict == .pass ? .host : .domain
            return names == [kind] && blocks.isEmpty && groups.isEmpty
        case .address:
            return names.isEmpty && groups.isEmpty && blocks.count == 1
                && blocks.allSatisfy { Int($0.length) == ($0.family == .ipv4 ? 32 : 128) }
        case .range:
            return names.isEmpty && groups.isEmpty && blocks.count == 1
        case .category:
            return names.isEmpty && blocks.isEmpty && groups == [.category]
        case .service:
            return names.isEmpty && blocks.isEmpty && groups == [.service]
        case .anywhere:
            return names.isEmpty && blocks.isEmpty && groups == [.anywhere]
        case .ownModelProvider:
            return names.allSatisfy { $0 == .host } && blocks.isEmpty && groups.isEmpty
        case .connectedServices:
            return names.isEmpty && blocks.isEmpty && groups.isEmpty
        }
    }
}
