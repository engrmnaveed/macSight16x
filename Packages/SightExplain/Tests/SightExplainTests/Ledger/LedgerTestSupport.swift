// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

// What the ledger's tests build inputs from. Times are seconds from `Clock.start`, which is the day's start unless a
// test says otherwise. Hosts are under .example and addresses from the documentation ranges.

/// One record of a connection, with every fact a test may change, and the facts of a plain ended one otherwise.
struct Record {
    var id = ConnectionID()
    var subject: Subject
    var destination: Destination
    /// The far end; by default the one a provider would give for the destination (`Flow.remote(of:)`).
    var remote: Observed<Endpoint>?
    var firstSeen = 10.0
    var firstSeenIsStart = true
    /// The last sighting; by default the end, or the first sighting of a connection that is open.
    var lastSeen: Double?
    var end: Double? = 20.0
    var endIsExact = true
    var bytes: Observed<ByteCounts> = .known(ByteCounts(sent: 100, received: 200))
    var firstContact: ConnectionActivity.FirstContact?
    var verdict: Verdict?
    var reason: ReasonCode?
    var hold: HoldFacts?
    var coverage = Flow.exact
    var interval: Duration?
    var direction: Observed<Direction> = .known(.outbound)

    init(_ subject: Subject, _ destination: Destination) {
        self.subject = subject
        self.destination = destination
    }

    /// The same record with some facts changed.
    func with(_ change: (inout Record) throws -> Void) rethrows -> Record {
        var record = self
        try change(&record)
        return record
    }

    /// The same record of a connection still open, last seen at `time`.
    func open(at time: Double) -> Record {
        with {
            $0.end = nil
            $0.lastSeen = time
        }
    }

    func activity() throws -> ConnectionActivity {
        try ConnectionActivity(
            id: id,
            subject: subject,
            tool: .subjectItself,
            destination: destination,
            remote: remote ?? Flow.remote(of: destination),
            direction: direction,
            bytes: bytes,
            firstSeen: Clock.at(firstSeen),
            firstSeenIsStart: firstSeenIsStart,
            lastSeen: Clock.at(lastSeen ?? end ?? firstSeen),
            end: end.map { ConnectionEnd(time: Clock.at($0), isExact: endIsExact) },
            firstContact: firstContact ?? Flow.firstContact(with: destination),
            verdict: verdict,
            reason: reason,
            hold: hold,
            coverage: coverage,
            interval: interval
        )
    }

    var input: BurstGrouper.Input {
        get throws { try .connection(activity()) }
    }
}

extension Record {
    static func carrying(_ sent: UInt64, _ received: UInt64) -> Observed<ByteCounts> {
        .known(ByteCounts(sent: sent, received: received))
    }

    static func contact(
        forActor: Observed<Bool>,
        forMac: Observed<Bool>
    ) throws -> ConnectionActivity.FirstContact {
        try ConnectionActivity.FirstContact(forActor: forActor, forMac: forMac)
    }

    /// Coverage that is exact in all but what is given.
    static func coverage(
        existence: Coverage = .exact,
        processes: Coverage = .exact,
        names: Coverage = .exact,
        bytes: Coverage = .exact
    ) -> ConnectionCoverage {
        ConnectionCoverage(
            existence: existence,
            process: processes,
            remoteAddress: .exact,
            hostName: names,
            bytes: bytes,
            startAndEnd: .exact,
            direction: .exact
        )
    }
}

/// Subjects with identifiers a test chooses, so that two can be one actor.
enum Actors {
    static func agent(
        _ actor: ActorID,
        session: SessionID?,
        running: Observed<Bool> = .known(true),
        rule: MatchRule = .codeSignature,
        strength: AttributionStrength = .observed,
        account: Subject.Account = .person,
        named name: String = "Claude Code"
    ) throws -> Subject {
        try Subject(
            id: actor,
            session: session,
            kind: .agent,
            name: .registered(BundledRegistry.entry(named: name)),
            basis: Subject.Basis(
                strength: strength,
                rule: rule,
                sessionRootRunning: session == nil ? nil : running
            ),
            account: account
        )
    }

    static func app(_ name: String, _ actor: ActorID = ActorID()) throws -> Subject {
        try Subject(
            id: actor,
            session: nil,
            kind: .app,
            name: .observed(ObservedString(name)),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil)
        )
    }

    /// A program of another account on this Mac.
    static func otherAccount(_ actor: ActorID = ActorID()) throws -> Subject {
        try Subject(
            id: actor,
            session: nil,
            kind: .program,
            name: .observed(ObservedString("program-x")),
            basis: Subject.Basis(strength: .observed, rule: nil, sessionRootRunning: nil),
            account: .another
        )
    }
}

extension DestinationLedger {
    /// The day for a test that says nothing of how far the connections were read: at the day's own start, when no time
    /// of it has passed that could be unread (`CoveredTime.isBehind(readThrough:at:)`).
    var day: LedgerDay {
        day(at: start)
    }
}

/// Ledgers made in one call, and one entry of a day.
enum Ledgers {
    /// The day of these inputs `at` a moment, or as `DestinationLedger.day` has it when a test gives none.
    static func day(
        _ inputs: [BurstGrouper.Input],
        start: Double = 0,
        scope: LedgerScope = .wholeDay,
        limits: DestinationLedger.Limits = .standard,
        at moment: Double? = nil
    ) -> LedgerDay {
        var ledger = DestinationLedger(start: Clock.at(start), scope: scope, limits: limits)
        ledger.apply(inputs)
        return moment.map { ledger.day(at: Clock.at($0)) } ?? ledger.day
    }

    static func day(
        of records: [Record],
        and others: [BurstGrouper.Input] = [],
        start: Double = 0,
        scope: LedgerScope = .wholeDay,
        limits: DestinationLedger.Limits = .standard,
        at moment: Double? = nil
    ) throws -> LedgerDay {
        try day(records.map { try $0.input } + others, start: start, scope: scope, limits: limits, at: moment)
    }

    /// The one entry of a day that has one.
    static func only(_ day: LedgerDay) throws -> LedgerEntry {
        try #require(day.entries.count == 1, "\(day.entries.count) entries")
        return try #require(day.entries.first)
    }

    static func limits(
        places: Int = 16384,
        thisMacPorts: Int = 1024,
        anotherAccountsPlaces: Int = 1024,
        countedPlaces: Int = 65536,
        users: Int = 32,
        hosts: Int = 32,
        endpoints: Int = 16,
        gaps: Int = 1024,
        openConnections: Int = ProviderStream.openRecordLimit
    ) -> DestinationLedger.Limits {
        DestinationLedger.Limits(
            places: places,
            thisMacPorts: thisMacPorts,
            anotherAccountsPlaces: anotherAccountsPlaces,
            countedPlaces: countedPlaces,
            users: users,
            hosts: hosts,
            endpoints: endpoints,
            gaps: gaps,
            openConnections: openConnections
        )
    }
}
