// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy

/// The day read plainly from every input at once: each connection's records in time order, each rule as a question
/// asked of them, and each entry's parts filtered from the whole list again. It uses nothing of how the ledger keeps a
/// day.
///
/// What it shares is the key and the byte order of a place (`LedgerPlace`), the timeline's ranks of attribution rules,
/// and the types it gives, which it makes through their public initializers: `LedgerDecisions` counts its groups in its
/// own. A mistake in one of those is the same on both sides, so the suites by rule hold them: `DestinationLedgerTests`
/// the places, `DestinationLedgerDecisionTests` the counts, `DestinationLedgerUserTests` the ranks.
///
/// It takes any number of open connections: what is past that limit is not its subject.
struct ReferenceLedger {
    let start: Date
    let scope: LedgerScope
    let limits: DestinationLedger.Limits
    var inputs: [BurstGrouper.Input] = []

    var day: LedgerDay {
        get throws {
            let counted = histories.filter { $0.isIn(scope, since: start) }
            var places: [LedgerPlace] = []
            for history in counted where !places.contains(history.place) {
                places.append(history.place)
            }
            places.sort { Order($0.orderBytes) < Order($1.orderBytes) }
            let entries = try places.prefix(limits.places).map { place in
                try entry(place, counted.filter { $0.place == place })
            }
            let left = places.dropFirst(limits.places)
            return try LedgerDay(
                start: start,
                scope: scope,
                entries: entries.sorted {
                    ($0.firstSeen, Order($0.place.orderBytes)) < ($1.firstSeen, Order($1.place.orderBytes))
                },
                rest: [Subject.Account.person, .another].compactMap { account in
                    let mine = left.filter { $0.account == account }
                    return mine.isEmpty ? nil : try rest(
                        account,
                        places: mine.count,
                        counted.filter { mine.contains($0.place) }
                    )
                },
                coverage: coverage(of: counted)
            )
        }
    }

    /// Every connection's records, an open one before the end at one moment.
    private var histories: [History] {
        var records: [ConnectionID: [ConnectionActivity]] = [:]
        for case let .connection(record) in inputs {
            records[record.id, default: []].append(record)
        }
        return records.values.map { list in
            History(records: list.sorted { one, two in
                one.moment == two.moment ? one.end == nil && two.end != nil : one.moment < two.moment
            })
        }
    }

    private var gapsOfTheDay: [ObservationGap] {
        inputs.compactMap { input in
            guard case let .gap(gap) = input, gap.stream == .connections, gap.gap.to >= start else { return nil }
            return gap.gap
        }
    }

    // MARK: Coverage

    private var listedGaps: [ObservationGap] {
        Array(Set(gapsOfTheDay).sorted {
            ($0.from, $0.to, $0.reason.rawValue) < ($1.from, $1.to, $1.reason.rawValue)
        }.prefix(limits.gaps))
    }

    private func coverage(of counted: [History]) -> LedgerCoverage {
        let latest = counted.map(\.last)
        var readings: [Observed<Date>] = []
        for case let .watermark(mark) in inputs {
            readings.append(mark.connections)
        }
        let known = readings.compactMap { reading -> Date? in
            if case let .known(time) = reading {
                time
            } else {
                nil
            }
        }
        let unknown: UnknownReason = readings.contains(.unknown(.notCovered)) ? .notCovered : .notReported
        let listed = listedGaps
        return LedgerCoverage(
            existence: Set(latest.map(\.coverage.existence)),
            names: Set(latest.map(\.coverage.hostName)),
            bytes: Set(latest.map(\.coverage.bytes)),
            longestInterval: latest.compactMap(\.interval).max(),
            gaps: listed,
            gapsLeftOut: gapsOfTheDay.count { !listed.contains($0) },
            readThrough: known.max().map { .known($0) } ?? .unknown(unknown),
            notFollowed: 0
        )
    }

    // MARK: Entries

    private func entry(_ place: LedgerPlace, _ members: [History]) throws -> LedgerEntry {
        let first = members.min { $0.sighting < $1.sighting }
        guard let first, let seen = members.map({ $0.seen(since: start) }).min(),
              let active = members.map(\.lastActivity).max()
        else { throw Refused.empty }
        return try LedgerEntry(
            destination: destination(first.last.destination, members),
            account: place.account,
            users: users(place, members),
            connections: members.count,
            openConnections: members.count { $0.isOpen },
            bytes: LedgerBytes(sent: sum(\.sent, members), received: sum(\.received, members)),
            firstSeen: seen,
            lastActivity: max(active, start),
            notKnownOutbound: members.count { !$0.records.allSatisfy(\.isKnownOutbound) },
            decisions: decisions(members),
            kept: place.site == .notKept ? nil : LedgerEntry.Kept(
                hosts: hosts(members),
                firstContact: firstContact(members)
            )
        )
    }

    private func rest(_ account: Subject.Account, places: Int, _ members: [History]) throws -> LedgerRest {
        try LedgerRest(
            account: account,
            places: places > limits.countedPlaces ? .atLeast(limits.countedPlaces) : .exact(places),
            connections: members.count,
            openConnections: members.count { $0.isOpen },
            bytes: LedgerBytes(sent: sum(\.sent, members), received: sum(\.received, members)),
            decisions: decisions(members),
            noted: firstContact(members.filter { $0.place.site != .notKept }).noted
        )
    }

    private func decisions(_ members: [History]) throws -> LedgerDecisions {
        try LedgerDecisions(members.map { history in
            LedgerDecisions.Group(
                verdict: history.last.verdict,
                reason: history.last.reason,
                hold: history.records.compactMap(\.hold).last?.outcome,
                isOpen: history.isOpen,
                connections: 1
            )
        })
    }

    private enum Refused: Error {
        case empty
    }

    private func destination(_ given: Destination, _ members: [History]) -> Destination {
        let naming: Destination.Naming = switch given.naming {
        case let .service(key, name, _):
            .service(key, name: name, host: .unknown(.notReported))
        case let .address(address, _):
            .address(
                address.ipv4MappedAsIPv4,
                nameUnknown: members.allSatisfy(\.namesWereNotCovered) ? .notCovered : .notReported
            )
        default:
            given.naming
        }
        return Destination(naming: naming, claim: nil, category: given.category, ownerKnown: given.ownerKnown)
    }

    private func users(_ place: LedgerPlace, _ members: [History]) -> LedgerUsers {
        guard place.account == .person else { return LedgerUsers(named: [], leftOut: members.count) }
        let keys = members.map(\.userKey)
        let listed = Array(Set(keys)).sorted { Order($0) < Order($1) }.prefix(limits.users)
        let named = listed.map { key in
            let mine = members.filter { $0.userKey == key }
            return LedgerUser(
                subject: subject(mine),
                connections: mine.count,
                firstSeen: mine.map { $0.seen(since: start) }.min() ?? start
            )
        }
        return LedgerUsers(
            // By the keys' order where two were first seen at one moment, which this sort keeps.
            named: named.enumerated().sorted {
                ($0.element.firstSeen, $0.offset) < ($1.element.firstSeen, $1.offset)
            }.map(\.element),
            leftOut: keys.count { !listed.contains($0) }
        )
    }

    /// The subject of some connections of one user: the first with the weakest rule, with the weakest of each other
    /// part any of their records gave.
    private func subject(_ members: [History]) -> Subject {
        let records = members.sorted { $0.sighting < $1.sighting }.flatMap(\.asThisUser)
        let ranks = records.map { BurstSubject.rank($0.subject.basis.rule) }
        let weakest = ranks.min() ?? 0
        let first = zip(records, ranks).first { $0.1 == weakest }?.0.subject ?? records[0].subject
        let roots = records.compactMap(\.subject.basis.sessionRootRunning)
        return first.with(
            strength: records.map(\.subject.basis.strength).min() ?? .none,
            sessionRootRunning: roots.min { BurstSubject.rank($0) < BurstSubject.rank($1) }
        )
    }

    private func hosts(_ members: [History]) -> LedgerHosts {
        let hosts = members.compactMap(\.host)
        let listed = Array(Set(hosts)).sorted { Order($0.untrustedBytes) < Order($1.untrustedBytes) }
            .prefix(limits.hosts)
        let named = listed.map { host in
            let mine = members.filter { $0.host == host }
            return LedgerHost(
                host: host,
                connections: mine.count,
                firstSeen: mine.map { $0.seen(since: start) }.min() ?? start,
                endpoints: endpoints(mine)
            )
        }
        return LedgerHosts(
            named: named.enumerated().sorted {
                ($0.element.firstSeen, $0.offset) < ($1.element.firstSeen, $1.offset)
            }.map(\.element),
            leftOut: hosts.count { !listed.contains($0) },
            notNamed: endpoints(members.filter { $0.host == nil })
        )
    }

    private func endpoints(_ members: [History]) -> LedgerEndpoints {
        let ends = members.compactMap(\.remote)
        let listed = Array(Set(ends)).sorted {
            (Order($0.address.orderBytes), $0.port) < (Order($1.address.orderBytes), $1.port)
        }.prefix(limits.endpoints)
        let seen = listed.map { end in
            members.filter { $0.remote == end }.map { $0.seen(since: start) }.min() ?? start
        }
        return LedgerEndpoints(
            named: listed.indices.sorted { (seen[$0], $0) < (seen[$1], $1) }.map { index in
                LedgerEndpoint(endpoint: listed[index], connections: ends.count { $0 == listed[index] })
            },
            leftOut: ends.count { !listed.contains($0) },
            notKnown: members.count - ends.count
        )
    }

    private func firstContact(_ members: [History]) -> LedgerFirstContact {
        let ofTheDay = members.filter { $0.first.firstSeen >= start }
        func contact(_ side: KeyPath<ConnectionActivity.FirstContact, Observed<Bool>>) -> LedgerContact {
            let answers = ofTheDay.map { $0.firstContact[keyPath: side] }
            if let time = zip(ofTheDay, answers).filter({ $0.1 == .known(true) }).map(\.0.first.firstSeen).min() {
                return .first(time)
            }
            for reason in [UnknownReason.notCovered, .notReported] where answers.contains(.unknown(reason)) {
                return .notKnown(reason)
            }
            return .seenBefore
        }
        return LedgerFirstContact(
            forActor: contact(\.forActor),
            forMac: contact(\.forMac),
            noted: ofTheDay.count { $0.firstContact.forActor == .known(true) && $0.last.verdict == .note }
        )
    }
}

// MARK: Amounts

private extension ReferenceLedger {
    /// A sum of what connections carried, which stops at the largest number and says when it did.
    func sum(_ side: KeyPath<ByteCounts, UInt64>, _ members: [History]) -> LedgerAmount {
        let amounts = members.map { $0.carried(side, since: start, gaps: listedGaps) }
        let numbers = amounts.compactMap { amount -> UInt64? in
            switch amount {
            case let .exact(number), let .atLeast(number): number
            case .notKnown: nil
            }
        }
        let areExact = amounts.allSatisfy { amount in
            if case .exact = amount {
                true
            } else {
                false
            }
        }
        var total: UInt64 = 0
        var isTooLarge = false
        for number in numbers {
            let room = UInt64.max - total
            isTooLarge = isTooLarge || number > room
            total += min(number, room)
        }
        let isWhole = areExact && !isTooLarge && gapsOfTheDay.allSatisfy(listedGaps.contains)
        if isWhole, !numbers.isEmpty {
            return .exact(total)
        }
        let reason: UnknownReason = amounts.contains(.notKnown(.notCovered)) ? .notCovered : .notReported
        return total > 0 ? .atLeast(total) : .notKnown(reason)
    }
}

/// Bytes compared one by one.
private struct Order: Comparable {
    let bytes: [UInt8]

    init(_ bytes: [UInt8]) {
        self.bytes = bytes
    }

    static func < (one: Order, two: Order) -> Bool {
        for (left, right) in zip(one.bytes, two.bytes) where left != right {
            return left < right
        }
        return one.bytes.count < two.bytes.count
    }
}
