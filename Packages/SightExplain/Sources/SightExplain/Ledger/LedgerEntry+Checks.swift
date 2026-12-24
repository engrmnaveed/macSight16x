// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

extension LedgerEntry {
    /// Refuses parts that contradict each other, or that say more than an entry may hold (`LedgerRefusal`).
    func check() throws(LedgerRefusal) {
        guard connections.number > 0 else { throw .noConnection }
        try checkDestination()
        try checkUsers()
        try Self.checkAmounts(bytes, of: connections)
        for part in [openConnections, notKnownOutbound] {
            try Self.checkPart(part, of: connections.number)
        }
        // Each user that is there now has an open connection of its own.
        try Self.checkPart(users.named.count(where: \.isOpenNow), of: openConnections)
        try Self.checkDecisions(decisions, connections: connections.number, openConnections: openConnections)
        if let kept {
            try checkHosts(kept.hosts)
            try checkFirstContact(kept.firstContact)
        }
        try checkTimes()
    }

    private func checkDestination() throws(LedgerRefusal) {
        guard destination.claim == nil else { throw .claimGiven }
        if case .service(_, _, .known) = destination.naming {
            throw .hostGivenWithService
        }
        // Neither of the two that are not kept has a category or an owner: either would say what kind of place it was.
        let isNotKept = destination == .notKept || destination == .ofBrowser
        guard kept == nil ? isNotKept : destination.naming != .notKept else {
            throw .keptDisagreesWithDestination
        }
        // `namesNoSite` is the rule a connection of another account's is held to when it is made. That a browser made
        // it is not said of another account's either.
        guard account == .person || destination.namesNoSite && !destination.isOfBrowser else {
            throw .namedForAnotherAccount
        }
    }

    private func checkUsers() throws(LedgerRefusal) {
        guard users.named.allSatisfy({ $0.subject.account == .person }), account == .person || users.named.isEmpty
        else { throw .namedForAnotherAccount }
        guard Set(users.named.map(\.subject.ledgerOrderBytes)).count == users.named.count else { throw .listedTwice }
        try Self.check(users.named.map(\.connections), and: [users.leftOut], add: connections.number)
    }

    /// Refuses a lower bound of nothing, and an exact amount of connections that may not be all there were.
    static func checkAmounts(_ bytes: LedgerBytes, of connections: LedgerCounted) throws(LedgerRefusal) {
        for amount in [bytes.sent, bytes.received] {
            switch amount {
            case .atLeast(0): throw .leastOfNothing
            case .exact where !connections.isExact: throw .exactOfSome
            case .exact, .atLeast, .notKnown: break
            }
        }
    }

    /// Refuses decisions that are not of these connections.
    static func checkDecisions(
        _ decisions: LedgerDecisions,
        connections: Int,
        openConnections: Int
    ) throws(LedgerRefusal) {
        try check(
            decisions.holds.map(\.decisions.connections),
            and: [decisions.withoutHold.connections],
            add: connections
        )
        try checkPart(sum([], and: decisions.holds.map(\.openConnections)), of: openConnections)
    }

    private func checkHosts(_ hosts: LedgerHosts) throws(LedgerRefusal) {
        guard Set(hosts.named.map(\.host)).count == hosts.named.count else { throw .listedTwice }
        let notNamed = try Self.connections(hosts.notNamed)
        try Self.check(hosts.named.map(\.connections), and: [hosts.leftOut, notNamed], add: connections.number)
        for host in hosts.named {
            guard try Self.connections(host.endpoints) == host.connections else { throw .countsDisagree }
        }
        let areOfDestination = switch destination.naming {
        case .service, .notKept: true
        case let .host(bound): hosts.named.allSatisfy { $0.host == bound.host } && notNamed == 0
        case .thisMac: hosts.named.isEmpty && hosts.leftOut == 0
        case .address:
            hosts.named.isEmpty && hosts.leftOut == 0
                && hosts.notNamed.named.allSatisfy { destination.agrees(with: .known($0.endpoint)) }
        }
        guard areOfDestination else { throw .hostNotOfDestination }
    }

    private func checkFirstContact(_ contact: LedgerFirstContact) throws(LedgerRefusal) {
        try Self.checkPart(contact.noted, of: decisions.noted)
        // One for this Mac can stand beside an actor's that is not known, or one of another actor's later on: Sight may
        // hold no history of the actor that made it (`ConnectionActivity.FirstContact`).
        if contact.forActor == .seenBefore, contact.forMac.time != nil {
            throw .firstContactsDisagree
        }
        if contact.forActor.time == nil, contact.noted > 0 {
            throw .firstContactsDisagree
        }
    }

    private func checkTimes() throws(LedgerRefusal) {
        // Written so that a time that is not a number is refused as well.
        guard lastActivity >= firstSeen else { throw .timesDisagree }
        var times = users.named.map(\.firstSeen)
        if let kept {
            times += kept.hosts.named.map(\.firstSeen)
            times += [kept.firstContact.forActor, kept.firstContact.forMac].compactMap(\.time)
        }
        for time in times {
            guard time >= firstSeen, time <= lastActivity else { throw .timesDisagree }
        }
        for user in users.named {
            guard user.lastSeen >= user.firstSeen, user.lastSeen <= lastActivity else { throw .timesDisagree }
        }
    }

    /// A count of some of `total`: none at all, or up to all of them.
    static func checkPart(_ count: Int, of total: Int) throws(LedgerRefusal) {
        guard count >= 0 else { throw .countNotPositive }
        guard count <= total else { throw .countsDisagree }
    }

    /// How many connections some addresses and ports count.
    private static func connections(_ endpoints: LedgerEndpoints) throws(LedgerRefusal) -> Int {
        guard Set(endpoints.named.map(\.endpoint)).count == endpoints.named.count else { throw .listedTwice }
        return try sum(endpoints.named.map(\.connections), and: [endpoints.leftOut, endpoints.notKnown])
    }

    /// Refuses parts that do not add up to `total`.
    private static func check(_ listed: [Int], and rest: [Int], add total: Int) throws(LedgerRefusal) {
        guard try sum(listed, and: rest) == total else { throw .countsDisagree }
    }

    /// The sum of counts: of what is listed, each above zero, and of the rest, none below it. A sum past what an `Int`
    /// holds is refused, never a crash.
    static func sum(_ listed: [Int], and rest: [Int]) throws(LedgerRefusal) -> Int {
        guard listed.allSatisfy({ $0 > 0 }), rest.allSatisfy({ $0 >= 0 }) else { throw .countNotPositive }
        var total = 0
        for count in listed + rest {
            let (next, overflow) = total.addingReportingOverflow(count)
            guard !overflow else { throw .countsDisagree }
            total = next
        }
        return total
    }
}

private extension LedgerContact {
    /// When the first contact was, if there was one.
    var time: Date? {
        if case let .first(time) = self {
            time
        } else {
            nil
        }
    }
}
