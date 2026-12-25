// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a set of connections adds up to: how many there were, where they went and how much they sent, each with what is
/// not known of it.
///
/// What is a service, and what is only an address, is `Destination.Naming.counted`. A service is told apart as the
/// timeline tells it (`BurstKey.Destination`), so the Agents list and Activity count one place as one, but for the
/// reason a port of this Mac is not known (`BurstKey.Destination.countedOnce`). A destination that is not kept is
/// counted as a connection and never as a place (`../decisions.md` #98).
struct ConnectionSum: Equatable {
    /// How many connections there were.
    private(set) var connections = 0

    /// How many of them went somewhere that is not kept.
    private(set) var notKept = 0

    /// How many of those a program that Sight knows to be a browser made (`Destination.isOfBrowser`).
    private(set) var ofBrowser = 0

    /// Each service, with what is known of whether it was new for the actor that contacted it.
    private(set) var named: [BurstKey.Destination: BurstTally.Fact] = [:]

    /// Each address with no name, once whatever the reason it has none.
    private(set) var addresses: Set<InternetAddress> = []

    /// What they sent in the day, added up as the day's ledger adds it up.
    private(set) var sent = LedgerAmountTally()

    /// The weakest coverage of that a connection happened and of whose it was.
    private(set) var existence = Coverage.exact

    /// Whether a source of the day can name where a connection went, or one of these shows that a source could: the
    /// rule a session's page has (`DayKnowledge.names`). Where none can, only a port of this Mac is told from an
    /// address, and it is no service, so no services are counted.
    private(set) var hasNames: Bool

    /// Makes the sum of no connection, on a day whose sources can name where one went, or cannot.
    init(hasNames: Bool) {
        self.hasNames = hasNames
    }

    /// Adds a connection, as it stands.
    mutating func add(_ connection: FollowedConnection) {
        let record = connection.record
        connections += 1
        hasNames = hasNames || record.coverage.hostName != .unavailable
        existence = existence.weaker(record.coverage.existence).weaker(record.coverage.process)
        let naming = record.destination.naming
        switch naming.counted {
        case .service:
            named[BurstKey.Destination(naming).countedOnce, default: BurstTally.Fact()].count(connection.isNew, 1)
        case let .address(address):
            addresses.insert(address)
        case .notKept:
            notKept += 1
            ofBrowser += record.destination.isOfBrowser ? 1 : 0
        }
        sent.count(connection.count.bytes.sent)
    }

    /// Adds what another set adds up to. A place in both is one.
    mutating func add(_ other: ConnectionSum) {
        connections += other.connections
        notKept += other.notKept
        ofBrowser += other.ofBrowser
        named.merge(other.named) { $0.adding($1) }
        addresses.formUnion(other.addresses)
        sent.merge(other.sent)
        hasNames = hasNames || other.hasNames
        existence = existence.weaker(other.existence)
    }

    /// Lets go of where they went, and of which places were new: the sum of the same connections had none said where
    /// (`ConnectionActivity.placeNotKept`).
    mutating func forgetPlaces() {
        (named, addresses) = ([:], [])
        (notKept, ofBrowser) = (connections, 0)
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

    /// The same connections as of the one look that found them open. Over a time a look can miss some, so what it
    /// finds is the least there were; of its own moment it misses none.
    var ofOneLook: ConnectionSum {
        var sum = self
        if existence == .sampled {
            sum.existence = .exact
        }
        return sum
    }
}

extension ConnectionSum {
    /// How many places they went to, of those that are kept: services, and addresses with no name.
    var places: Int {
        named.count + addresses.count
    }

    /// How many connections there were.
    var connectionCount: Figure<Int> {
        Figure(counting: connections, weakest: existence)
    }

    /// How many services they went to, of the places that are kept. Not known when none is kept, or where no source has
    /// names: that is no count of zero.
    var services: Figure<Int> {
        guard connections > notKept, hasNames else { return Figure(notKnown: .notCovered) }
        return Figure(counting: named.count, weakest: existence)
    }

    /// How many addresses with no name they went to, of the places that are kept.
    var addressCount: Figure<Int> {
        guard connections > notKept else { return Figure(notKnown: .notCovered) }
        return Figure(counting: addresses.count, weakest: existence)
    }

    /// How many of the services were new for the actor that contacted them: with no service, none.
    var newServices: Figure<Int> {
        guard connections > notKept, hasNames else { return Figure(notKnown: .notCovered) }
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

    /// How many bytes they sent in the day.
    var bytesSent: Figure<UInt64> {
        switch sent.value(allLeast: existence != .exact) {
        case let .exact(bytes): Figure(exactly: bytes)
        case let .atLeast(bytes): Figure(counting: bytes, weakest: existence.weaker(.sampled))
        case let .notKnown(reason): Figure(notKnown: reason)
        }
    }
}

extension ServiceTotals {
    /// One actor's totals.
    ///
    /// Where a place it reached is not kept, how many places there were is not known. An app or macOS is then told by
    /// its connections (the owner's ruling of 16 December 2026 on browsers; for macOS, the lead's on the feed's
    /// review). An agent's or a bot's session is told by the places that are kept, as the least there were, which is
    /// what its page says of it (`SessionSummary`); and by its connections only when none is kept.
    ///
    /// `isTodaysPart` says that a session began before today, so that these are not of all of it.
    init(_ sum: ConnectionSum, isSession: Bool = false, isTodaysPart: Bool = false) {
        if sum.notKept == 0 {
            self.init(places: sum, of: sum, isTodaysPart: isTodaysPart)
        } else if isSession, sum.connections > sum.notKept {
            self.init(places: sum.missingSome(true), of: sum, isTodaysPart: isTodaysPart)
        } else {
            self.init(places: nil, of: sum, isTodaysPart: isTodaysPart)
        }
    }

    /// Several programs' totals: the places that are kept, and what all of them sent. With `leavesOut`, nothing on the
    /// page says that some of their places are not kept, so those that are count as the least there were.
    init(ofKept sum: ConnectionSum, leavesOut: Bool) {
        self.init(places: sum.missingSome(leavesOut), of: sum)
    }

    /// What `sum` sent, told by the places of `places`, or with none by its connections.
    private init(places: ConnectionSum?, of sum: ConnectionSum, isTodaysPart: Bool = false) {
        services = places?.services ?? Figure(notKnown: .notCovered)
        newServices = places?.newServices ?? Figure(notKnown: .notCovered)
        addresses = places?.addressCount ?? Figure(notKnown: .notCovered)
        connections = places == nil ? sum.connectionCount : nil
        sent = sum.bytesSent
        self.isTodaysPart = isTodaysPart
    }
}

extension BurstKey.Destination {
    /// The same place for every reason a port of this Mac is not known, as an address with no name is one, and as the
    /// day's ledger has it (`LedgerPlace`). The timeline tells the reasons apart, since its lines can say them.
    var countedOnce: Self {
        guard case let .thisMac(port) = self, !port.isKnown else { return self }
        return .thisMac(.unknown(.notReported))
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
