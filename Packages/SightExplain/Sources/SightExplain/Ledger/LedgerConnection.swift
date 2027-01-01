// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import SightPolicy

/// One connection as its records so far say it is: what an entry counts of it, and nothing its latest record took
/// back.
///
/// Where it went and who made it are its latest record's. A record that names another place replaces all that was held
/// of the one before, so a connection whose destination is no longer kept holds nothing of where it went.
struct LedgerConnection: Sendable, Equatable {
    let id: ConnectionID
    let firstSeen: Date
    private(set) var lastActivity: Date
    /// The latest moment any record knew it to be open, which says whether it is in the day once it is over.
    private(set) var lastKnownOpen: Date
    private(set) var end: ConnectionEnd?

    /// The part of the subject that tells one from another, and the subject with the weakest basis its records gave.
    private(set) var user: BurstKey.Subject
    private(set) var subject: BurstSubject

    private(set) var place: LedgerPlace
    /// The destination as an entry gives it: no claimed name, and no host of a service.
    private(set) var destination: Destination
    private(set) var host: HostName?
    private(set) var remote: Endpoint?
    /// Given by the first record with this subject and this place. A later one need not repeat it.
    private(set) var firstContact: ConnectionActivity.FirstContact

    private(set) var verdict: Verdict?
    private(set) var reason: ReasonCode?
    private(set) var hold: HoldFacts.Outcome?
    private(set) var isNotKnownOutbound: Bool
    private(set) var carried: LedgerCount
    private(set) var coverage: ConnectionCoverage
    private(set) var interval: Duration?

    /// The connection of its first record, for a day that began at `start`.
    init(_ record: ConnectionActivity, start: Date) {
        id = record.id
        firstSeen = record.firstSeen
        lastActivity = record.latestActivity
        lastKnownOpen = record.lastKnownOpen
        end = record.end
        user = BurstKey.Subject(record.subject)
        subject = BurstSubject(record.subject)
        place = LedgerPlace(record.destination, account: record.subject.account)
        destination = record.destination.asLedgerShows(for: record.subject.account)
        host = record.destination.naming.boundHost
        remote = record.remote.ledgerEndpoint
        firstContact = record.firstContact
        verdict = record.verdict
        reason = record.reason
        hold = record.hold?.outcome
        isNotKnownOutbound = !record.isKnownOutbound
        carried = LedgerCount(record, start: start)
        coverage = record.coverage
        interval = record.interval
    }

    var isOpen: Bool {
        end == nil
    }

    var sighting: LedgerSighting {
        LedgerSighting(time: firstSeen, connection: id)
    }

    /// Takes in a later record. One older than those before it says nothing new, unless it ends the connection.
    mutating func note(_ record: ConnectionActivity) {
        guard record.latestActivity >= lastActivity || record.end != nil else { return }
        lastActivity = max(lastActivity, record.latestActivity)
        lastKnownOpen = max(lastKnownOpen, record.lastKnownOpen)
        end = record.end
        let nextUser = BurstKey.Subject(record.subject)
        let nextPlace = LedgerPlace(record.destination, account: record.subject.account)
        if nextUser != user || nextPlace != place {
            firstContact = record.firstContact
        }
        if nextUser == user {
            subject.note(record.subject)
        } else {
            user = nextUser
            subject = BurstSubject(record.subject)
        }
        let isSamePlace = nextPlace == place
        place = nextPlace
        destination = record.destination.asLedgerShows(for: record.subject.account)
        host = record.destination.naming.boundHost ?? (isSamePlace ? host : nil)
        remote = record.remote.ledgerEndpoint ?? (isSamePlace ? remote : nil)
        verdict = record.verdict
        reason = record.reason
        hold = record.hold?.outcome ?? hold
        isNotKnownOutbound = isNotKnownOutbound || !record.isKnownOutbound
        carried.note(record)
        coverage = record.coverage
        interval = record.interval
    }
}

private extension Destination {
    /// The destination as an entry of an account's gives it: without a name the program only claimed, without the one
    /// host of a service, and with an IPv4-mapped IPv6 address as the IPv4 address it carries. Of another account
    /// nothing says that a browser connected (`LedgerPlace`).
    func asLedgerShows(for account: Subject.Account) -> Destination {
        switch naming {
        case let .service(key, name, _):
            withoutClaim(named: .service(key, name: name, host: .unknown(.notReported)))
        case let .address(address, reason):
            withoutClaim(named: .address(address.ipv4MappedAsIPv4, nameUnknown: reason))
        case .host, .thisMac:
            withoutClaim(named: naming)
        case .notKept where account == .person && self == .ofWebView:
            .ofWebView
        case .notKept:
            isOfBrowser && account == .person ? .ofBrowser : .notKept
        }
    }
}

private extension Observed<Endpoint> {
    /// The far end, with an IPv4-mapped IPv6 address as the IPv4 address it carries, or `nil` when it is not known.
    var ledgerEndpoint: Endpoint? {
        guard case let .known(endpoint) = self else { return nil }
        return Endpoint(address: endpoint.address.ipv4MappedAsIPv4, port: endpoint.port)
    }
}
