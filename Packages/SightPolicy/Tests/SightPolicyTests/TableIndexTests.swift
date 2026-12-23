// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a table is looked up by, held against a plain walk of its records over random tables.
@Suite("Table index")
struct TableIndexTests {
    static func eachTable(_ check: (UInt64, DecisionTable, TableIndex) throws -> Void) throws {
        for seed in FuzzRun(defaultCount: 200).seeds {
            let table = try RandomDecision(seed: seed).table
            try check(seed, table, TableIndex(TableReader(table)))
        }
    }

    @Test func `each list and rule finds its own entries, and all of them`() throws {
        try Self.eachTable { seed, table, index in
            let lists = TableDecoding.lists(
                scopes: table.scopes,
                rules: table.rules,
                entries: TableDecoding.Entries(
                    names: table.nameEntries,
                    addresses: table.addressEntries,
                    groups: table.groupEntries
                )
            )
            var places: [EntryListIndex.Place] = []
            for scope in table.scopes.indices {
                places += [ScopeList.never, .alwaysAsk, .mayReach].map { index.lists.place($0, ofScope: scope) }
            }
            places += table.rules.indices.map { index.lists.place(ofRule: $0) }
            #expect(places.count == lists.count, "seed \(seed)")
            for (place, list) in zip(places, lists) {
                #expect(Array(table.nameEntries[index.lists.names(place)]) == Array(list.names), "seed \(seed)")
                #expect(
                    Array(table.addressEntries[index.lists.addresses(place)]) == Array(list.addresses),
                    "seed \(seed)"
                )
                #expect(Array(table.groupEntries[index.lists.groups(place)]) == Array(list.groups), "seed \(seed)")
            }
        }
    }

    @Test func `the rules of a subject are those the table lists for it, in its order`() throws {
        try Self.eachTable { seed, table, index in
            for subject in Set(table.rules.map(\.subject)) where subject != .everyone {
                let expected = table.rules.indices.filter { table.rules[$0].subject == subject }.map { UInt32($0) }
                #expect(index.rules.rules(for: subject) == expected, "seed \(seed)")
            }
            for agent in table.actors.indices.map({ UInt32($0) }) {
                let expected = table.rules.indices.filter { place in
                    guard case .agentInProject(agent, _) = table.rules[place].subject else { return false }
                    return true
                }
                #expect(index.rules.rules(inAnyProjectOf: agent) == expected.map { UInt32($0) }, "seed \(seed)")
            }
            #expect(index.rules.rules(for: .actor(.max)).isEmpty, "seed \(seed)")
        }
    }

    @Test func `a flow meets every rule for everyone but those that name one name it is not known by`() throws {
        var leftOut = 0
        var met = 0
        try Self.eachTable { seed, table, index in
            let forEveryone = table.rules.indices.filter { table.rules[$0].subject == .everyone }
            let named = forEveryone.reduce(into: [Int: UInt32]()) { named, rule in
                guard [.host, .domain].contains(table.rules[rule].target) else { return }
                named[rule] = table.nameEntries[index.lists.names(index.lists.place(ofRule: rule))].first?.name
            }
            let names = Set(named.values).sorted()
            for known in [[], names, names.filter { $0.isMultiple(of: 2) }] {
                let expected = forEveryone.filter { rule in named[rule].map(known.contains) ?? true }
                let found = index.rules.everyoneElse + known.flatMap(index.rules.everyone(on:))
                #expect(found.sorted() == expected.map { UInt32($0) }, "seed \(seed)")
                // Each is in the table's order, so that no rule after one that decides is matched.
                #expect(index.rules.everyoneElse == index.rules.everyoneElse.sorted(), "seed \(seed)")
                #expect(known.map(index.rules.everyone(on:)).allSatisfy { $0 == $0.sorted() }, "seed \(seed)")
                leftOut += forEveryone.count - expected.count
                met += expected.count { named[$0] != nil }
            }
        }
        #expect(leftOut > 0 && met > 0)
    }

    @Test func `an actor's scopes are its own, its default first`() throws {
        try Self.eachTable { seed, table, _ in
            let reader = TableReader(table)
            for actor in table.actors.indices.map({ UInt32($0) }) {
                let scopes = Array(reader.scopes(of: actor))
                #expect(scopes == table.scopes.indices.filter { table.scopes[$0].owner == actor }, "seed \(seed)")
                #expect(scopes.dropFirst().allSatisfy { table.scopes[$0].project != nil }, "seed \(seed)")
                #expect(reader.hasScope(actor) == !scopes.isEmpty, "seed \(seed)")
                #expect(reader.isPaused(actor) == table.paused.contains(actor), "seed \(seed)")
            }
            for session in table.sessions {
                #expect(reader.session(session.root) == session, "seed \(seed)")
            }
        }
    }
}
