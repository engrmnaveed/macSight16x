// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a set of connections adds up to: how many there were, where they went and how much they sent, each with what is
/// not known of it.
///
/// A destination is told apart as the timeline tells it (`BurstKey.Destination`), so the Agents list and Activity count
/// one place as one. A destination that is not kept is counted as a connection and never as a place
/// (`../decisions.md` #98).
struct ConnectionSum: Equatable {
    /// How many connections there were.
    private(set) var connections = 0

    /// How many of them went somewhere that is not kept.
    private(set) var notKept = 0

    /// Each kept destination, with what is known of whether it was new for the actor that contacted it.
    private(set) var destinations: [BurstKey.Destination: BurstTally.Fact] = [:]

    /// What the connections with a known count sent, and why any count is not known.
    private(set) var sent = BurstTally.Sum()

    /// How many connections have a known count.
    private(set) var counted = 0

    /// The weakest coverage of that a connection happened and of whose it was.
    private(set) var existence = Coverage.exact

    /// The weakest coverage of the counts that are known.
    private(set) var bytes = Coverage.exact

    /// Adds a connection, as it stands.
    mutating func add(_ connection: FollowedConnection) {
        let record = connection.record
        connections += 1
        existence = existence.weaker(record.coverage.existence).weaker(record.coverage.process)
        switch BurstKey.Destination(record.destination.naming) {
        case .notKept:
            notKept += 1
        case let destination:
            destinations[destination, default: BurstTally.Fact()].count(connection.isNew, 1)
        }
        sent.count(record.bytes.map(\.sent), 1)
        if record.bytes.isKnown {
            counted += 1
            bytes = bytes.weaker(record.coverage.bytes)
        }
    }

    /// Adds what another set adds up to. A destination in both is one.
    mutating func add(_ other: ConnectionSum) {
        connections += other.connections
        notKept += other.notKept
        destinations.merge(other.destinations) { $0.adding($1) }
        sent.add(other.sent)
        counted += other.counted
        existence = existence.weaker(other.existence)
        bytes = bytes.weaker(other.bytes)
    }
}

extension ConnectionSum {
    /// How many connections there were.
    var connectionCount: Figure<Int> {
        Figure(counting: connections, weakest: existence)
    }

    /// How many places they went to, of those that are kept. Not known when none is kept: that is no count of zero.
    var services: Figure<Int> {
        guard !destinations.isEmpty else { return Figure(notKnown: .notCovered) }
        return Figure(counting: destinations.count, weakest: existence)
    }

    /// How many of those places were new for the actor that contacted them.
    var newServices: Figure<Int> {
        let facts = destinations.values.map(\.value)
        let known = facts.count(where: \.isKnown)
        var missing = BurstTally.Unknown()
        for case let .unknown(reason) in facts {
            missing.count(reason, 1)
        }
        guard known > 0 || missing.reason != nil else { return Figure(notKnown: .notCovered) }
        return Figure(
            counting: facts.count { $0 == .known(true) },
            hasKnownPart: known > 0,
            missing: missing.reason,
            weakest: existence
        )
    }

    /// How many bytes they sent.
    var bytesSent: Figure<UInt64> {
        Figure(
            counting: sent.saturated,
            hasKnownPart: counted > 0,
            missing: sent.unknown.reason,
            weakest: existence.weaker(bytes)
        )
    }
}

extension ServiceTotals {
    /// The totals of a set of connections. They agree as they are made: the new places are among the places.
    init(_ sum: ConnectionSum) {
        services = sum.services
        newServices = sum.newServices
        sent = sum.bytesSent
    }
}

private extension BurstTally.Unknown {
    mutating func add(_ other: Self) {
        notCovered += other.notCovered
        notReported += other.notReported
    }
}

private extension BurstTally.Fact {
    func adding(_ other: Self) -> Self {
        var both = self
        both.yes += other.yes
        both.unknown.add(other.unknown)
        return both
    }
}

private extension BurstTally.Sum {
    mutating func add(_ other: Self) {
        total += other.total
        unknown.add(other.unknown)
    }
}
