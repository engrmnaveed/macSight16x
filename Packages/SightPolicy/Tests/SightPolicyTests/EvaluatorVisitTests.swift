// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightPolicy
import Testing

/// How much of a table is looked at to decide one flow, counted. Nothing is timed here: a time says as much about what
/// else the Mac is doing. What a decision takes is measured by `EvaluatorCostTests`, when asked for.
///
/// The evaluator counts nothing itself. The test asks it for the rules, scopes and grants that bear on a flow, and runs
/// its own searches over their entries with reads that are counted. No match is reported to a search, so none ends
/// early: a count is at least what the decision itself looks at.
@Suite("What a decision looks at")
struct EvaluatorVisitTests {
    /// How many records of each kind.
    struct Count: Equatable {
        var entries = 0
        var rules = 0
        var scopes = 0
        var grants = 0

        /// The most of each kind in either.
        func most(_ other: Count) -> Count {
            Count(
                entries: max(entries, other.entries),
                rules: max(rules, other.rules),
                scopes: max(scopes, other.scopes),
                grants: max(grants, other.grants)
            )
        }

        func isWithin(_ bound: Count) -> Bool {
            most(bound) == bound
        }
    }

    /// The most that may be looked at for one flow under the stated large policy, close above what is: 676 entries, 156
    /// rules, 5 scopes and 80 grants.
    static let bound = Count(entries: 750, rules: 170, scopes: 5, grants: 80)

    /// What is looked at for one flow. In Watch a second verdict is worked out, over the same records.
    static func looked(_ evaluator: PolicyEvaluator, _ flow: FlowKey) -> Count {
        let table = evaluator.table
        let lists = evaluator.index.lists
        let places = DestinationPlaces(flow.destination, in: table.pool)
        let keys = DestinationKeys(flow.destination, places, table: table, index: evaluator.index)
        var count = Count()
        func rules(_ rules: [UInt32]) {
            count.rules += rules.count
            for rule in rules {
                count.entries += entries(evaluator, lists.place(ofRule: Int(rule)), keys)
            }
        }
        rules(evaluator.index.rules.everyone(knownBy: keys.names))
        for member in table.members(of: flow.actor) {
            for group in evaluator.rules(naming: member) {
                rules(group.places)
            }
            for scope in evaluator.scopes(for: member).compactMap(\.self) {
                count.scopes += 1
                for list in ScopeList.allCases {
                    count.entries += entries(evaluator, lists.place(list, ofScope: scope), keys)
                }
            }
            let subjects = [member.session?.inTable.map(TableGrant.Subject.session), member.place.map { .actor($0) }]
            count.grants += subjects.compactMap(\.self).map { evaluator.grants(of: $0).count }.reduce(0, +)
        }
        return count
    }

    /// The entries of one list or rule that its searches look at, each time they do.
    private static func entries(
        _ evaluator: PolicyEvaluator,
        _ list: EntryListIndex.Place,
        _ keys: DestinationKeys
    ) -> Int {
        let table = evaluator.table
        let lists = evaluator.index.lists
        var read = 0
        _ = evaluator.strongest(in: lists.names(list), keys.names, place: {
            read += 1
            return table.nameEntries[$0].name
        }, match: { _, _ in nil })
        // Entries on anywhere name no key: each is read, for its ports, and then the others are searched.
        let groups = lists.groups(list)
        let first = TableSearch.first(in: groups) {
            read += 1
            return table.groupEntries[$0].kind == .anywhere
        }
        read += first - groups.lowerBound
        _ = evaluator.strongest(in: first ..< groups.upperBound, keys.groups, place: {
            read += 1
            return table.groupEntries[$0].key
        }, match: { _, _ in nil })
        for address in [keys.address, keys.carried].compactMap(\.self) {
            _ = evaluator.matchBlocks(lists.addresses(list), holding: address, keys) {
                read += 1
                return table.addressEntries[$0]
            }
        }
        return read
    }

    /// The table holds about 96,000 entries, 1,000 rules, 1,000 grants and 320 scopes. A flow is in at most five
    /// sessions here, each under one scope.
    @Test func `a flow under a large policy is decided by looking at few of its records`() throws {
        let evaluator = try EvaluatorCostTests.large()
        let table = evaluator.table
        let held = table.nameEntries.count + table.addressEntries.count + table.groupEntries.count
        #expect(held > 90000 && table.rules.count == 1000 && table.grants.count == 1000 && table.scopes.count >= 320)
        var random = TableRandom(seed: 3)
        var most = Count()
        for _ in 0 ..< 3000 {
            most = most.most(Self.looked(evaluator, EvaluatorCostTests.asked(&random).flow))
        }
        #expect(most.isWithin(Self.bound), "looked at \(most)")
        // Each kind is looked at, or its bound would hold for nothing.
        let least = Count(entries: 500, rules: 100, scopes: 5, grants: 50)
        #expect(least.isWithin(most), "looked at \(most)")
    }
}
