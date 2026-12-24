// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore

/// The roll-ups worked out a second time, from a list of what was written: a plain reading of store.md §15.10 with no
/// SQL, which the store's are held to.
struct PlainRollUps {
    /// One connection as it stands.
    struct Connection {
        var firstSeen: Double
        var source: ConnectionProviderID
        var actor: ActorKey
        var session: SessionRoot?
        var destination: DestinationKey?
        var startIsExact: Bool
        var end: Double?
        var bytes: ByteCounts?
        var wasRevised = false

        var hasEnded: Bool {
            end != nil
        }
    }

    /// Where connections went: a minute's destination, or an hour's class.
    enum Place: Hashable {
        case known(DestinationKey)
        case notKnown
        case kind(DestinationClass)

        /// The class an hour was read with, or `nil` for one that is not known: these worlds write none.
        init?(_ destinations: Observed<DestinationClass>) {
            guard case let .known(kind) = destinations else { return nil }
            self = .kind(kind)
        }
    }

    struct Key: Hashable {
        var source: ConnectionProviderID
        var actor: ActorKey
        var session: SessionRoot?
        var place: Place
    }

    typealias Rows = [Key: FlowTally]

    /// The tiers, by how many seconds a row covers.
    static let tiers: [Int64] = [60, 3600]

    var connections: [UInt8: Connection] = [:]

    /// How many connections were ever first seen in each minute, those deleted since included.
    var everOpened: [Int64: Int] = [:]

    /// The connections changed since the job last ran.
    private(set) var changed: Set<UInt8> = []

    /// What the job left, by tier and start.
    var stored: [Int64: [Int64: Rows]] = [60: [:], 3600: [:]]

    /// The time ages are measured from, in seconds after the hour, once the job deleted what was too old.
    var reference: Double?

    /// When Sight read, from the beginning of each run to how far it came. The first are the fixture's.
    var runs: [ClosedRange<Double>] = [0 ... 0]

    /// How often each case that is rare was met.
    private(set) var met: [String: Int] = [:]

    // MARK: - What happens

    /// Counts a case that is rare.
    mutating func note(_ case: String) {
        met[`case`, default: 0] += 1
    }

    mutating func change(_ number: UInt8, _ change: (inout Connection) -> Void) {
        guard var connection = connections[number] else { return }
        change(&connection)
        connections[number] = connection
        changed.insert(number)
    }

    mutating func open(_ number: UInt8, _ connection: Connection) {
        everOpened[Self.start(of: connection.firstSeen, 60), default: 0] += 1
        connections[number] = connection
        changed.insert(number)
    }

    /// The job ran to its end.
    mutating func roll() {
        for tier in Self.tiers {
            for number in changed {
                guard let connection = connections[number] else { continue }
                let start = Self.start(of: connection.firstSeen, tier)
                if let before = stored[tier]?[start] {
                    let isWhole = Self.count(made(tier, start)) >= Self.count(before)
                    note(isWhole ? "made again by the job" : "left by the job")
                }
            }
            stored[tier] = current(tier)
        }
        changed = []
    }

    /// Some connections grew too old, or were cut for size.
    mutating func delete(_ numbers: [UInt8]) {
        for number in numbers {
            connections[number] = nil
        }
    }

    /// A revision found that a connection is a browser's.
    mutating func forgetFarEnd(of number: UInt8) {
        guard let connection = connections[number], connection.destination != .notKept else { return }
        change(number) { $0.destination = .notKept }
        if connection.destination != nil {
            remakeAtOnce(minuteOf: connection.firstSeen)
        }
    }

    /// A revision gave a connection to another actor or session, and its far end stays. A minute that lost connections
    /// goes on counting it under what it had, so no row of it says where any went.
    mutating func move(_ number: UInt8) {
        guard let connection = connections[number], let destination = connection.destination, destination != .notKept
        else { return }
        for tier in Self.tiers {
            let start = Self.start(of: connection.firstSeen, tier)
            let before = stored[tier]?[start] ?? [:]
            if Self.count(made(tier, start)) < Self.count(before) {
                stored[tier]?[start] = Self.folded(before) { _ in true }
                note("folded for one revised")
            }
        }
    }

    /// A browser was named, and what was stored of where it went is cleared.
    mutating func scrub(_ actor: ActorKey) {
        let kept = connections.filter { $0.value.actor == actor && $0.value.destination != .notKept }
        let moved = kept.filter { $0.value.wasRevised && changed.contains($0.key) }.map(\.value.firstSeen)
        for number in kept.keys {
            change(number) { $0.destination = .notKept }
        }
        for tier in Self.tiers {
            stored[tier] = stored[tier]?.mapValues { Self.folded($0) { $0.actor == actor } }
        }
        for firstSeen in moved {
            remakeAtOnce(minuteOf: firstSeen)
            note("revised to it before it was named")
        }
    }

    /// Makes a connection's minute and hour again now, where they were made at all. In one that lost connections, no
    /// row says where any went.
    private mutating func remakeAtOnce(minuteOf firstSeen: Double) {
        for tier in Self.tiers {
            let start = Self.start(of: firstSeen, tier)
            guard let before = stored[tier]?[start] else { continue }
            let made = made(tier, start)
            let isWhole = Self.count(made) >= Self.count(before)
            stored[tier]?[start] = isWhole ? made : Self.folded(before) { _ in true }
            note(isWhole ? "made again at once" : "folded at once")
        }
    }

    // MARK: - What there is to read

    /// Every minute or hour as it should read now: made from the connections there are, unless it counted more. One
    /// past its time is not made again for a connection that is still there.
    func current(_ tier: Int64) -> [Int64: Rows] {
        let before = stored[tier] ?? [:]
        let there = connections.values.map { Self.start(of: $0.firstSeen, tier) }.filter { !isPast($0, tier) }
        let starts = Set(before.keys).union(there)
        return Dictionary(uniqueKeysWithValues: starts.map { start in
            let made = made(tier, start)
            let kept = before[start] ?? [:]
            return (start, Self.count(made) >= Self.count(kept) ? made : kept)
        })
    }

    /// How many connections each hour counted that are gone.
    func missing() -> [Int64: Int] {
        current(3600).reduce(into: [:]) { missing, hour in
            let there = connections.values.count { Self.start(of: $0.firstSeen, 3600) == hour.key }
            let counted = Self.count(hour.value)
            if counted > there {
                missing[hour.key] = counted - there
            }
        }
    }

    private func made(_ tier: Int64, _ start: Int64) -> Rows {
        var rows: [Key: [Connection]] = [:]
        for connection in connections.values where Self.start(of: connection.firstSeen, tier) == start {
            let key = Key(
                source: connection.source,
                actor: connection.actor,
                session: connection.session,
                place: Self.place(connection.destination, tier)
            )
            rows[key, default: []].append(connection)
        }
        return rows.mapValues(Self.tally)
    }

    static func start(of second: Double, _ tier: Int64) -> Int64 {
        Made.minute + Int64((second / Double(tier)).rounded(.down)) * tier
    }

    private static func place(_ destination: DestinationKey?, _ tier: Int64) -> Place {
        guard tier == 3600 else { return destination.map(Place.known) ?? .notKnown }
        return switch destination?.kind {
        case nil: .kind(.notKnown)
        case .thisMac: .kind(.thisMac)
        case .notKept: .kind(.notKept)
        case .address, .boundHost: .kind(.unrecognized)
        }
    }

    private static func tally(_ connections: [Connection]) -> FlowTally {
        let known = connections.compactMap(\.bytes)
        return FlowTally(
            connections: connections.count,
            exactStarts: connections.count(where: \.startIsExact),
            ended: connections.count(where: \.hasEnded),
            bytes: known.isEmpty ? nil : ByteCounts(sent: sum(known.map(\.sent)), received: sum(known.map(\.received))),
            bytesUnknown: connections.count - known.count
        )
    }

    /// A sum, held at the greatest number the store keeps.
    private static func sum(_ numbers: [UInt64]) -> UInt64 {
        numbers.reduce(0) { min($0 + min($1, UInt64(Int64.max)), UInt64(Int64.max)) }
    }

    static func count(_ rows: Rows) -> Int {
        rows.values.reduce(0) { $0 + $1.connections }
    }

    /// The rows with the places of some of them not kept, those that become one added up.
    private static func folded(_ rows: Rows, _ isFolded: (Key) -> Bool) -> Rows {
        var folded: [Key: [FlowTally]] = [:]
        for (key, tally) in rows {
            var key = key
            if isFolded(key) {
                key.place = switch key.place {
                case .kind: .kind(.notKept)
                case .known, .notKnown: .known(.notKept)
                }
            }
            folded[key, default: []].append(tally)
        }
        return folded.mapValues { tallies in
            let known = tallies.compactMap(\.bytes)
            return FlowTally(
                connections: tallies.reduce(0) { $0 + $1.connections },
                exactStarts: tallies.reduce(0) { $0 + $1.exactStarts },
                ended: tallies.reduce(0) { $0 + $1.ended },
                bytes: known.isEmpty ? nil : ByteCounts(
                    sent: sum(known.map(\.sent)),
                    received: sum(known.map(\.received))
                ),
                bytesUnknown: tallies.reduce(0) { $0 + $1.bytesUnknown }
            )
        }
    }
}
