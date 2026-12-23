// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The connections of a generated stream: new ones, and the records of open ones as they change and end.
extension GeneratedStream.Maker {
    /// A record for some of the open connections: a change, a stricter line, another subject or destination, or an
    /// end.
    mutating func updates() throws -> [BurstGrouper.Input] {
        var inputs: [BurstGrouper.Input] = []
        var kept: [GeneratedStream.Live] = []
        for var connection in live {
            guard chance(30, &random) else {
                kept.append(connection)
                continue
            }
            if chance(12, &random) {
                change(&connection)
                forgetContact(&connection)
            } else if connection.hold == nil, chance(10, &random) {
                relocate(&connection)
                forgetContact(&connection)
            }
            let ends = chance(35, &random)
            try inputs.append(.connection(record(connection, end: ends)))
            if !ends {
                kept.append(connection)
            }
        }
        live = kept
        return inputs
    }

    /// Makes a connection's line stricter, or ends a hold, or holds it again.
    mutating func change(_ connection: inout GeneratedStream.Live) {
        if let hold = connection.hold, chance(50, &random) {
            let outcome = HoldFacts.Outcome.allCases.randomElement(using: &random) ?? .waiting
            connection.hold = HoldFacts(id: hold.id, attempted: hold.attempted, outcome: outcome)
            connection.verdict = switch outcome {
            case .waiting: .hold
            case .keptStoppedByYou, .stoppedAtTimeout: .stop
            case .allowedOnce, .allowedForSession, .addedToScope: .pass
            }
        } else if connection.hold != nil || connection.verdict == .stop || chance(60, &random) {
            let other = holds(for: connection).filter { $0 != connection.hold?.id }.randomElement(using: &random)
            connection.hold = other.map { HoldFacts(id: $0, attempted: attempted(), outcome: .waiting) }
            connection.verdict = .hold
            connection.reason = .scored
        } else {
            connection.verdict = .stop
            connection.reason = [.lockdown, .pausedActor].randomElement(using: &random)
        }
    }

    /// Now and then a later record that does not repeat the first record's first contact, as an adapter that does not
    /// keep to its contract would send.
    mutating func forgetContact(_ connection: inout GeneratedStream.Live) {
        if chance(30, &random), let none = try? ConnectionActivity.FirstContact(
            forActor: .known(false),
            forMac: .known(false)
        ) {
            connection.contact = none
        }
    }

    /// Gives a connection with no hold another subject (another actor or session) or another destination (an
    /// address that gets its name, say), so that it moves to the burst of its new key.
    mutating func relocate(_ connection: inout GeneratedStream.Live) {
        if chance(50, &random) {
            connection.subject = Int.random(in: 0 ..< subjects.count, using: &random)
        } else {
            connection.destination = destinations.randomElement(using: &random) ?? connection.destination
        }
    }

    /// The two holds of a connection's subject and destination.
    mutating func holds(for connection: GeneratedStream.Live) -> [HoldID] {
        let pair = GeneratedStream.Pair(
            subject: connection.subject,
            destination: BurstKey.Destination(connection.destination.naming)
        )
        if let known = holds[pair] {
            return known
        }
        let made = (0 ..< 2).map { _ in HoldID(rawValue: Self.uuid(&random)) }
        holds[pair] = made
        return made
    }

    /// A new connection. One in seven is reported late, up to a little more than M after it was first seen; half of
    /// those go to the latest new connection's subject and destination, about M back, where a burst that has spread
    /// close to its span may be.
    mutating func newConnection() throws -> ConnectionActivity {
        let late = chance(15, &random)
        let aimed = late && chance(50, &random) ? latest : nil
        let back = if aimed == nil {
            Int.random(in: 1 ... span + 5, using: &random)
        } else {
            span + Int.random(in: -2 ... 5, using: &random)
        }
        let actor: [Observed<Bool>] = [.known(true), .known(false), .unknown(.notReported)]
        let forActor = actor.randomElement(using: &random) ?? .known(false)
        let mac: [Observed<Bool>] = forActor == .known(false) ? [.known(false), .unknown(.notCovered)] : actor
        var connection = try GeneratedStream.Live(
            id: ConnectionID(rawValue: Self.uuid(&random)),
            subject: aimed?.subject ?? Int.random(in: 0 ..< subjects.count, using: &random),
            destination: aimed?.destination ?? destinations.randomElement(using: &random) ?? Places.thisMac(1),
            tool: tools.randomElement(using: &random) ?? .subjectItself,
            firstSeen: late ? time - Double(back) : time,
            isStart: chance(70, &random),
            contact: ConnectionActivity.FirstContact(
                forActor: forActor,
                forMac: mac.randomElement(using: &random)
                    ?? .known(false)
            ),
            interval: chance(50, &random) ? nil : .seconds(Int.random(in: 1 ... 5, using: &random)),
            blind: !countsAll && chance(15, &random)
        )
        let kind = Int.random(in: 0 ..< 100, using: &random)
        if kind < 15 {
            connection.verdict = .stop
            connection.reason = [.lockdown, .never, nil].randomElement(using: &random).flatMap(\.self)
        } else if kind < 40 {
            connection.hold = try HoldFacts(
                id: #require(holds(for: connection).randomElement(using: &random)),
                attempted: attempted(),
                outcome: .waiting
            )
            connection.verdict = .hold
            connection.reason = .scored
        } else {
            connection.verdict = [nil, .pass, .note].randomElement(using: &random).flatMap(\.self)
            // Half the passes are by a scope, chosen without drawing from the generator, so that the streams the seeds
            // gave before the burst counted decisions stay the same.
            let byScope = connection.verdict == .pass && connection.id.rawValue.uuid.0.isMultiple(of: 2)
            connection.reason = byScope ? .inScope : nil
        }
        let ends = chance(35, &random)
        if !ends {
            live.append(connection)
        }
        if !late {
            latest = (connection.subject, connection.destination)
        }
        return try record(connection, end: ends)
    }

    mutating func attempted() -> Observed<UInt64> {
        chance(20, &random) ? .unknown(.notReported) : .known(UInt64.random(in: 0 ... 5_000_000, using: &random))
    }

    /// A record of a connection as it stands now. An end comes at the last sighting, or a little after it.
    mutating func record(_ connection: GeneratedStream.Live, end: Bool) throws -> ConnectionActivity {
        let bytes: Observed<ByteCounts> = if connection.blind {
            .unknown(.notCovered)
        } else if !countsAll, chance(15, &random) {
            .unknown(.notReported)
        } else {
            .known(ByteCounts(
                sent: UInt64.random(in: 0 ... 1_000_000, using: &random),
                received: chance(5, &random) ? UInt64.max : UInt64.random(in: 0 ... 9_000_000, using: &random)
            ))
        }
        return try Flow.record(
            connection.id,
            subject: subjects[connection.subject].randomElement(using: &random) ?? subjects[0][0],
            destination: connection.destination,
            tool: connection.tool,
            bytes: bytes,
            firstSeen: connection.firstSeen,
            firstSeenIsStart: connection.isStart,
            lastSeen: time,
            end: end ? time + (chance(30, &random) ? 0.25 : 0) : nil,
            // None is worked out for a destination that is not kept, and one given with it is refused.
            firstContact: connection.destination.naming == .notKept ? nil : connection.contact,
            verdict: connection.verdict,
            reason: connection.reason,
            hold: connection.hold,
            interval: connection.interval,
            direction: direction(),
            directionInferred: chance(10, &random)
        )
    }

    /// A record's direction: mostly outbound, now and then inbound or not known, so that one connection's records can
    /// disagree, as a provider's may.
    mutating func direction() -> Observed<Direction> {
        guard chance(20, &random) else { return .known(.outbound) }
        return chance(50, &random) ? .known(.inbound) : .unknown(.notReported)
    }
}
