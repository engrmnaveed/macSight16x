// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a set of connections adds up to: how many there were, where they went and how much they sent, each with what is
/// not known of it.
///
/// What is a service, and what is only an address, is `Destination.Naming.counted`. A service is told apart as the
/// timeline tells it (`BurstKey.Destination`), so the Agents list and Activity count one place as one. A destination
/// that is not kept is counted as a connection and never as a place (`../decisions.md` #98).
struct ConnectionSum: Equatable {
    /// How many connections there were.
    private(set) var connections = 0

    /// How many of them went somewhere that is not kept.
    private(set) var notKept = 0

    /// Each service, with what is known of whether it was new for the actor that contacted it.
    private(set) var named: [BurstKey.Destination: BurstTally.Fact] = [:]

    /// Each address with no name, once whatever the reason it has none.
    private(set) var addresses: Set<InternetAddress> = []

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
        let naming = record.destination.naming
        switch naming.counted {
        case .service:
            named[BurstKey.Destination(naming), default: BurstTally.Fact()].count(connection.isNew, 1)
        case let .address(address):
            addresses.insert(address)
        case .notKept:
            notKept += 1
        }
        sent.count(record.bytes.map(\.sent), 1)
        if record.bytes.isKnown {
            counted += 1
            bytes = bytes.weaker(record.coverage.bytes)
        }
    }

    /// Adds what another set adds up to. A place in both is one.
    mutating func add(_ other: ConnectionSum) {
        connections += other.connections
        notKept += other.notKept
        named.merge(other.named) { $0.adding($1) }
        addresses.formUnion(other.addresses)
        sent.add(other.sent)
        counted += other.counted
        existence = existence.weaker(other.existence)
        bytes = bytes.weaker(other.bytes)
    }

    /// The same connections where others may have been missed, so that each figure is the least it can be. With
    /// `missed` false it is as it was.
    func missingSome(_ missed: Bool) -> ConnectionSum {
        var sum = self
        if missed {
            sum.existence = existence.weaker(.sampled)
        }
        return sum
    }
}

extension ConnectionSum {
    /// How many connections there were.
    var connectionCount: Figure<Int> {
        Figure(counting: connections, weakest: existence)
    }

    /// How many services they went to, of the places that are kept. Not known when none is kept: that is no count of
    /// zero.
    var services: Figure<Int> {
        guard connections > notKept else { return Figure(notKnown: .notCovered) }
        return Figure(counting: named.count, weakest: existence)
    }

    /// How many addresses with no name they went to, of the places that are kept.
    var addressCount: Figure<Int> {
        guard connections > notKept else { return Figure(notKnown: .notCovered) }
        return Figure(counting: addresses.count, weakest: existence)
    }

    /// How many of the services were new for the actor that contacted them: with no service, none.
    var newServices: Figure<Int> {
        guard connections > notKept else { return Figure(notKnown: .notCovered) }
        let facts = named.values.map(\.value)
        let known = facts.count(where: \.isKnown)
        var missing = BurstTally.Unknown()
        for case let .unknown(reason) in facts {
            missing.count(reason, 1)
        }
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
    /// One actor's totals. Where a place it reached is not kept, how many places there were is not known, and it is
    /// told by its connections (the owner's ruling of 16 December 2026 on browsers; for macOS, the lead's on the
    /// feed's review).
    init(_ sum: ConnectionSum) {
        let isWhole = sum.notKept == 0
        services = isWhole ? sum.services : Figure(notKnown: .notCovered)
        newServices = isWhole ? sum.newServices : Figure(notKnown: .notCovered)
        addresses = isWhole ? sum.addressCount : Figure(notKnown: .notCovered)
        connections = isWhole ? nil : sum.connectionCount
        sent = sum.bytesSent
    }

    /// Several apps' totals: the places of those whose places are kept, and what all of them sent. That a browser's
    /// are not among them is a line of its own on the page (`Sentence.browsersNotKept`).
    init(ofKept sum: ConnectionSum) {
        services = sum.services
        newServices = sum.newServices
        addresses = sum.addressCount
        connections = nil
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
