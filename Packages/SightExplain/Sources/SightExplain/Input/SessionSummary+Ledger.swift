// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

public extension SessionSummary {
    /// The summary of a session from its own ledger (`LedgerScope.session`), or a refusal of a ledger that is not this
    /// session's. The commands are the caller's: a ledger counts connections.
    ///
    /// It counts what the page's rows show, so that the sentence, the caption and the rows agree, and what the Agents
    /// list counts of the same connections (`ServiceTotals`):
    ///
    /// - **A place not kept is no service,** and with one the services are the least there were, as are the new ones.
    ///   With no place kept, how many there were is not known, and the connections are counted instead.
    /// - **They are the least there were** also when the ledger lists only some of the places, or when connections may
    ///   have been missed (`LedgerCoverage`).
    /// - **Where no source has names it counts addresses alone:** how many services they are is not known, and a port
    ///   of this Mac is neither a service nor an address the session reached (`LedgerSummary` counts a day alike).
    /// - **A ledger with no connection gives no figure:** it says nothing of what its source would have seen.
    /// - **The time is today** when the session began before the day did, since the ledger counts from there on.
    init(
        _ day: LedgerDay,
        of subject: Subject,
        commands: Figure<Int>,
        knowing knowledge: DayKnowledge
    ) throws(InputRefusal) {
        guard let session = subject.session else { throw .subjectHasNoSession }
        guard let life = day.scope.life,
              day.scope == .session(session, actor: subject.id, account: subject.account, life: life)
        else { throw .ledgerOfAnotherSubject }
        let places = SessionPlaces(day, haveNames: knowledge.names)
        let bytes = day.bytes(of: subject.account)
        try self.init(
            subject: subject,
            services: places.services,
            newServices: places.newServices,
            addresses: places.addresses,
            connections: places.connections,
            sent: Figure(bytes.sent, seen: day.seen),
            received: Figure(bytes.received, seen: day.seen),
            commands: commands,
            period: life.start.isBefore(day.start) ? .today : .session,
            knowsAmounts: knowledge.amounts
        )
    }
}

/// What a session's ledger counts of the places that are kept, or of the connections where none is. The line for the
/// places that do not show in Glance and in the Now view reads it too (`TopPlaces`), so that the counts agree.
struct SessionPlaces {
    let services: Figure<Int>
    let newServices: Figure<Int>
    let addresses: Figure<Int>
    let connections: Figure<Int>?

    init(_ day: LedgerDay, haveNames: Bool) {
        let seen = day.seen
        let kept = day.entries.filter { !$0.place.isNotKept }
        guard !kept.isEmpty else {
            services = Figure(notKnown: .notCovered)
            newServices = Figure(notKnown: .notCovered)
            addresses = Figure(notKnown: .notCovered)
            let count = day.entries.reduce(0) { $0 + $1.connections.number }
            connections = count == 0 ? nil : Figure(counting: count, weakest: seen)
            return
        }
        connections = nil
        let isPart = kept.count < day.entries.count || !day.rest.isEmpty
        let weakest = isPart ? seen.weaker(.sampled) : seen
        let named = kept.filter { !$0.isAddressAlone }
        guard haveNames else {
            // With no name only a port of this Mac is told from an address, and it is no service.
            services = Figure(notKnown: .notCovered)
            newServices = Figure(notKnown: .notCovered)
            addresses = Figure(counting: kept.count - named.count, weakest: weakest)
            return
        }
        services = Figure(counting: named.count, weakest: weakest)
        addresses = Figure(counting: kept.count - named.count, weakest: weakest)

        let contacts = named.compactMap(\.kept?.firstContact.forActor)
        var missing = BurstTally.Unknown()
        for case let .notKnown(reason) in contacts {
            missing.count(reason, 1)
        }
        newServices = Figure(
            counting: contacts.count(where: \.isFirst),
            hasKnownPart: contacts.contains(where: \.isKnown),
            missing: missing.reason,
            weakest: weakest
        )
    }
}

private extension LedgerContact {
    var isFirst: Bool {
        switch self {
        case .first: true
        case .seenBefore, .notKnown: false
        }
    }

    var isKnown: Bool {
        switch self {
        case .first, .seenBefore: true
        case .notKnown: false
        }
    }
}

private extension LedgerDay {
    /// How surely its connections are told of: the weakest coverage of that one happened and of whose it was, and no
    /// better than sampled when one may have been missed.
    var seen: Coverage {
        coverage.existence.union(coverage.processes)
            .reduce(coverage.mayHaveMissed ? .sampled : .exact) { $0.weaker($1) }
    }
}

private extension Figure<UInt64> {
    /// An amount of a ledger as a figure: the least there may have been is one from sampling. With a connection among
    /// them that was only worked out, it is worked out too, as the count of services is, and no line says it.
    init(_ amount: LedgerAmount, seen: Coverage) {
        self = switch amount {
        case let .exact(bytes): Figure(exactly: bytes)
        case let .atLeast(bytes): Figure(counting: bytes, weakest: seen.weaker(.sampled))
        case let .notKnown(reason): Figure(notKnown: reason)
        }
    }
}
