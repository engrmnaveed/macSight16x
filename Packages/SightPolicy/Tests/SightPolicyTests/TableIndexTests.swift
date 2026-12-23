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
            let table = try RandomDecision(seed: seed).evaluator.table
            try check(seed, table, TableIndex(table))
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
            for subject in Set(table.rules.map(\.subject)) {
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
            let forEveryone = table.rules.count { $0.subject == .everyone }
            #expect(index.rules.everyone.count == forEveryone, "seed \(seed)")
        }
    }

    @Test func `an actor's scopes are its own, its default first`() throws {
        try Self.eachTable { seed, table, _ in
            for actor in table.actors.indices.map({ UInt32($0) }) {
                let scopes = Array(table.scopes(of: actor))
                #expect(scopes == table.scopes.indices.filter { table.scopes[$0].owner == actor }, "seed \(seed)")
                #expect(scopes.dropFirst().allSatisfy { table.scopes[$0].project != nil }, "seed \(seed)")
                #expect(table.hasScope(actor) == !scopes.isEmpty, "seed \(seed)")
                #expect(table.isPaused(actor) == table.paused.contains(actor), "seed \(seed)")
            }
            for session in table.sessions {
                #expect(table.session(session.root) == session, "seed \(seed)")
            }
        }
    }
}
