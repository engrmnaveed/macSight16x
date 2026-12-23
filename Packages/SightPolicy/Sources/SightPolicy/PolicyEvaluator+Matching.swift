// SPDX-License-Identifier: Apache-2.0

/// How the entries of one list or rule match a flow (policy-engine §3.1, §8.2). Each answer is the strongest match any
/// of the entries makes; `MatchUse` then says how far it counts.
extension PolicyEvaluator {
    /// The most entries on addresses that are looked at one by one. A longer list is searched, one block length after
    /// another.
    static let fewEntries = 16

    /// The strongest match of a list's entries, whatever they name.
    func match(_ list: EntryListIndex.Place, _ keys: DestinationKeys) -> MatchBasis? {
        let named = matchNamed(list, keys)
        return named == .confirmed ? named : matchAnywhere(list, keys) ?? named
    }

    /// The strongest match of a list's entries that name something narrower than anywhere.
    func matchNamed(_ list: EntryListIndex.Place, _ keys: DestinationKeys) -> MatchBasis? {
        let byName = matchNames(index.lists.names(list), keys)
        guard byName != .confirmed else { return byName }
        let byGroup = matchGroups(index.lists.groups(list), keys)
        guard byGroup != .confirmed else { return byGroup }
        return matchAddresses(list, keys) ?? byGroup ?? byName
    }

    /// The strongest match of a list's entries on anywhere, which their ports and direction still narrow.
    func matchAnywhere(_ list: EntryListIndex.Place, _ keys: DestinationKeys) -> MatchBasis? {
        var best: MatchBasis?
        for place in index.lists.groups(list) {
            let entry = table.groupEntries[place]
            // They come before the entries on a category or a service.
            guard entry.kind == .anywhere, best != .confirmed else { break }
            best = keys.admission(entry.terms) ?? best
        }
        return best
    }

    // MARK: The searches

    /// The strongest match between entries and the keys of a destination, both in the pool's order. The fewer of the
    /// two are gone through and looked up among the others. `place` reads the key of an entry, and nothing else of an
    /// entry is read before its key is one of the destination's: a test counts what is looked at by it.
    func strongest(
        in range: Range<Int>,
        _ keys: [DestinationKeys.Key],
        place: (Int) -> UInt32,
        match: (Int, DestinationKeys.Key) -> MatchBasis?
    ) -> MatchBasis? {
        var best: MatchBasis?
        if range.count <= keys.count {
            for entry in range where best != .confirmed {
                let wanted = place(entry)
                let found = TableSearch.first(in: 0 ..< keys.count) { keys[$0].place < wanted }
                if found < keys.count, keys[found].place == wanted {
                    best = match(entry, keys[found]) ?? best
                }
            }
        } else {
            for key in keys {
                var entry = TableSearch.first(in: range) { place($0) < key.place }
                while best != .confirmed, entry < range.upperBound, place(entry) == key.place {
                    best = match(entry, key) ?? best
                    entry += 1
                }
            }
        }
        return best
    }

    /// The strongest match of entries on addresses, in the table's order, with a block that holds the address. `entry`
    /// reads one of them: a test counts what is looked at by it.
    func matchBlocks(
        _ range: Range<Int>,
        holding address: PolicyAddress,
        _ keys: DestinationKeys,
        entry: (Int) -> TableAddressEntry
    ) -> MatchBasis? {
        var best: MatchBasis?
        guard range.count > Self.fewEntries else {
            for place in range where best != .confirmed {
                let found = entry(place)
                if TableBlock(holding: address, length: found.block.length) == found.block {
                    best = keys.admission(found.terms) ?? best
                }
            }
            return best
        }
        for length in index.entries.lengths(address.family) {
            let block = TableBlock(holding: address, length: length)
            let wanted = block.order(after: 0)
            var place = TableSearch.first(in: range) { entry($0).order < wanted }
            while best != .confirmed, place < range.upperBound {
                let found = entry(place)
                guard found.block == block else { break }
                best = keys.admission(found.terms) ?? best
                place += 1
            }
        }
        return best
    }
}

private extension PolicyEvaluator {
    func matchNames(_ range: Range<Int>, _ keys: DestinationKeys) -> MatchBasis? {
        strongest(in: range, keys.names, place: { table.nameEntries[$0].name }, match: { place, key in
            let entry = table.nameEntries[place]
            let basis = switch entry.kind {
            case .host: key.exact
            case .domain: key.basis(isUnderUnconfirmed: entry.terms.underDomainUnconfirmed)
            }
            return weaker(basis, keys.admission(entry.terms))
        })
    }

    func matchGroups(_ range: Range<Int>, _ keys: DestinationKeys) -> MatchBasis? {
        // Entries on anywhere come first and name no key.
        let first = TableSearch.first(in: range) { table.groupEntries[$0].kind == .anywhere }
        // Then categories, then services, as their keys stand in the pool.
        return strongest(
            in: first ..< range.upperBound,
            keys.groups,
            place: { table.groupEntries[$0].key },
            match: { place, key in
                let terms = table.groupEntries[place].terms
                return weaker(key.basis(isUnderUnconfirmed: terms.underDomainUnconfirmed), keys.admission(terms))
            }
        )
    }

    /// The strongest match by the address: a block that holds it or, only where there is none, one that holds the IPv4
    /// address it carries. Where the address is not known, any block the list names in the flow's direction, by itself
    /// or through a category or a service, may be where the flow goes.
    func matchAddresses(_ list: EntryListIndex.Place, _ keys: DestinationKeys) -> MatchBasis? {
        guard let address = keys.address else {
            return index.lists.namesBlock(list, keys.direction) ? .unconfirmed : nil
        }
        let range = index.lists.addresses(list)
        let own = matchBlocks(range, holding: address, keys) { table.addressEntries[$0] }
        guard own == nil, let carried = keys.carried else { return own }
        return matchBlocks(range, holding: carried, keys) { table.addressEntries[$0] }.map { _ in .unconfirmed }
    }

    func weaker(_ one: MatchBasis?, _ other: MatchBasis?) -> MatchBasis? {
        guard let one, let other else { return nil }
        return min(one, other)
    }
}
