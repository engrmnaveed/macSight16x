// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightStore
import Testing

/// Made-up stretches in which a browser's programs are found out late, against the same with none of their far ends
/// ever stored (store.md §15.8): no difference while every connection is there, and later only what the document says.
struct FlowStoreProgramWorldTests {
    @Test(.serialized, arguments: 1 ... 60)
    func `what is left is what there would be had no far end of the browser's been stored`(seed: UInt64) async throws {
        var world = try await ProgramWorld(seed: seed, pace: .hours)
        try await world.play(steps: 120)
        for table in ProgramWorld.Table.allCases {
            let (late, never) = try await world.rows(table)
            #expect(late == never, "\(table)")
        }
        let next = try await world.late.rows("SELECT next_rev FROM flow_progress")
        #expect(try await next == world.late.rows("SELECT max(rev) + 1 FROM flow"), "every one taken is a connection's")
    }

    /// What went by its age cannot be told apart any more. No far end of the browser's is left all the same.
    @Test(.serialized, arguments: 1 ... 40)
    func `once connections are gone less is kept of the others, and no place of the browser's`(
        seed: UInt64
    ) async throws {
        var world = try await ProgramWorld(seed: seed, pace: .months)
        try await world.play(steps: 160)
        let (late, never) = try await world.rows(.farEnds)
        #expect(late == never)
        try await Self.compareContacts(world)
        try await Self.compareRollUps(world, .minute)
        try await Self.compareRollUps(world, .hour)
        try await Self.compareFirsts(world)
    }

    /// No contact is there that the browser alone made. None begins earlier than it would have, but for one: a contact
    /// of an agent's own that went on because a connection of the browser's was the agent's, for a time or in a session
    /// of its own.
    private static func compareContacts(_ world: ProgramWorld) async throws {
        let (late, never) = try await world.rows(.contacts)
        let wanted = Dictionary(uniqueKeysWithValues: never.map { ($0[0] + " " + $0[1], $0) })
        for contact in late {
            let without = try #require(wanted[contact[0] + " " + contact[1]], "the browser's")
            let (first, last) = try (number(contact[2]), number(contact[3]))
            let place = try place(contact[1])
            let isOwn = isAgent(contact[0]) && world.lentPlaces.contains(place) && world.connections.values.contains {
                $0.isAgents && $0.place == place && $0.firstSeen == first
            }
            #expect(try isOwn || first >= number(without[2]))
            #expect(try last <= number(without[3]))
        }
        let others = { (rows: [[String]]) in
            try rows.filter { try !isMixed($0[0]) && !world.lentPlaces.contains(place($0[1])) }
        }
        let (left, there) = try (others(late), others(never))
        #expect(left == there, "nothing of the browser's was ever theirs")
        let places = try await world.rows(.destinations)
        #expect(Set(places.late.map { $0[0] }).isSubset(of: places.never.map { $0[0] }))
    }

    /// Every row that says where is one that would be there, and the counts are all the same. An actor that has no
    /// program of the browser's loses its places only where one connection of the browser's was another actor's first:
    /// nothing tells whose row counted it.
    private static func compareRollUps(_ world: ProgramWorld, _ tier: RollUpTier) async throws {
        let (late, never) = try await world.rows(tier == .minute ? .minutes : .hours)
        let notKept = tier == .minute ? "04" : "3"
        #expect(Set(late.filter { $0[4] != notKept }).isSubset(of: never), "\(tier)")
        let revised = world.revisedStarts(tier)
        let others = { (rows: [[String]]) in rows.filter { !isMixed($0[2]) && !revised.contains($0[0]) } }
        #expect(others(late) == others(never), "\(tier)")
        func counts(_ rows: [[String]]) throws -> [[String]: Int] {
            try Dictionary(rows.map { try (Array($0[0 ..< 4]), Int(number($0[5]))) }, uniquingKeysWith: +)
        }
        let (counted, wanted) = try (counts(late), counts(never))
        #expect(counted == wanted, "\(tier)")
    }

    /// A connection may be called new though something forgotten was there before it. The other way round it is only
    /// where something that was there before it has gone by its age: another's, and then it is true that the place was
    /// not new, or one of the browser's before anyone knew of it.
    private static func compareFirsts(_ world: ProgramWorld) async throws {
        let (late, never) = try await world.rows(.firsts)
        let stored = try Set(late.map { try #require(UInt8($0[0], radix: 16)) })
        for (row, without) in zip(late, never) where row != without {
            try #require(row[0] == without[0])
            let number = try #require(UInt8(row[0], radix: 16))
            let connection = try #require(world.connections[number])
            guard row[1] < without[1] || row[3] < without[3] else { continue }
            let isAnyGone = world.connections.contains { other, value in
                other < number && value.place == connection.place && !stored.contains(other)
            }
            #expect(isAnyGone, "all that was there before is still stored")
        }
    }

    // MARK: - Reading a row

    /// Whether an actor is macOS, the app that a browser's program connected for, or the browser that others' did.
    private static func isMixed(_ actor: String) -> Bool {
        actor.hasPrefix("3") || actor.hasSuffix(hex("/Mail.app")) || actor.hasSuffix(hex("/Shared.app"))
    }

    private static func hex(_ text: String) -> String {
        text.utf8.map { String(format: "%02X", $0) }.joined()
    }

    private static func isAgent(_ actor: String) -> Bool {
        actor.hasPrefix("0")
    }

    private static func place(_ key: String) throws -> UInt8 {
        try #require(UInt8(key.suffix(2), radix: 16))
    }

    private static func number(_ text: String) throws -> Double {
        try #require(Double(text))
    }
}
