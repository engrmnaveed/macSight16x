// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Where the entries of each list of a scope, and of each rule, stand in a table's entry sections.
///
/// A table gives each list only its counts, and its entries follow those of every list and rule before it
/// (policy-engine §8.1). Finding one would mean adding up all the counts before it, so the sums are kept here.
struct EntryListIndex {
    /// One list of a scope, or one rule: its place among every list of every scope, in the order of `ScopeList`, and
    /// then every rule.
    struct Place {
        let value: Int
    }

    /// Where each list's entries start in each section, and, last, where the sections end.
    private let names: [UInt32]
    private let addresses: [UInt32]
    private let groups: [UInt32]

    /// For each list, the directions in which it names a block of addresses, by itself or through a category or a
    /// service, as `Direction.tableCode` bits. A flow whose address is not known may match any of them, unconfirmed.
    private let blockDirections: [UInt8]

    /// How many lists the scopes have, before the rules' own.
    private let scopeLists: Int

    init(_ table: DecisionTable) {
        let counts = table.scopes.flatMap(\.lists) + table.rules.map(\.counts)
        names = Self.starts(counts, \.names)
        addresses = Self.starts(counts, \.addresses)
        groups = Self.starts(counts, \.groups)
        scopeLists = table.scopes.count * ScopeList.allCases.count

        var withBlock: Set<UInt32> = []
        for item in table.classes {
            guard case .block = item.pattern else { continue }
            let service = table.services[Int(item.service)]
            withBlock.insert(service.key)
            withBlock.insert(service.category)
        }
        var directions = [UInt8](repeating: 0, count: counts.count)
        for list in counts.indices {
            for entry in table.addressEntries[Self.range(addresses, list)] {
                directions[list] |= entry.terms.direction.tableCode
            }
            for entry in table.groupEntries[Self.range(groups, list)]
                where entry.kind != .anywhere && withBlock.contains(entry.key)
            {
                directions[list] |= entry.terms.direction.tableCode
            }
        }
        blockDirections = directions
    }

    private static func starts(_ counts: [TableCounts], _ count: KeyPath<TableCounts, UInt32>) -> [UInt32] {
        var starts: [UInt32] = [0]
        starts.reserveCapacity(counts.count + 1)
        var total: UInt32 = 0
        for list in counts {
            total += list[keyPath: count]
            starts.append(total)
        }
        return starts
    }

    private static func range(_ starts: [UInt32], _ list: Int) -> Range<Int> {
        Int(starts[list]) ..< Int(starts[list + 1])
    }

    /// The place of one list of a scope.
    func place(_ list: ScopeList, ofScope scope: Int) -> Place {
        Place(value: scope * ScopeList.allCases.count + list.tableOrder)
    }

    /// The place of a rule.
    func place(ofRule rule: Int) -> Place {
        Place(value: scopeLists + rule)
    }

    /// The list's entries on names.
    func names(_ list: Place) -> Range<Int> {
        Self.range(names, list.value)
    }

    /// The list's entries on blocks of addresses.
    func addresses(_ list: Place) -> Range<Int> {
        Self.range(addresses, list.value)
    }

    /// The list's entries on groups of destinations, those on anywhere first.
    func groups(_ list: Place) -> Range<Int> {
        Self.range(groups, list.value)
    }

    /// Whether the list names a block of addresses for flows in a direction, or in either where it is not known.
    func namesBlock(_ list: Place, _ direction: Direction?) -> Bool {
        let directions = blockDirections[list.value]
        return directions & (direction?.tableCode ?? .max) != 0
    }
}

private extension ScopeList {
    /// Where the list stands among a scope's three (`TableScope.lists`).
    var tableOrder: Int {
        switch self {
        case .never: 0
        case .alwaysAsk: 1
        case .mayReach: 2
        }
    }
}
