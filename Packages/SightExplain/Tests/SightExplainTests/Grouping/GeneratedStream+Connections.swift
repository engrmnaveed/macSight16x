// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// The connections of a generated stream: new ones, and the records of open ones as they change and end.
extension GeneratedStream.Maker {
    /// A record for some of the open connections: a change, a stricter line, or an end.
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

    /// Makes a connection's line stricter, or ends or starts a hold.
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
            let other = holds.filter { $0 != connection.hold?.id }.randomElement(using: &random)
            connection.hold = other.map { HoldFacts(id: $0, attempted: attempted(), outcome: .waiting) }
            connection.verdict = .hold
            connection.reason = .scored
        } else {
            connection.verdict = .stop
            connection.reason = [.lockdown, .pausedActor].randomElement(using: &random)
        }
    }

    mutating func newConnection() throws -> ConnectionActivity {
        let late = chance(15, &random)
        let actor: [Observed<Bool>] = [.known(true), .known(false), .unknown(.notReported)]
        let forActor = actor.randomElement(using: &random) ?? .known(false)
        let mac: [Observed<Bool>] = forActor == .known(false) ? [.known(false), .unknown(.notCovered)] : actor
        var connection = try GeneratedStream.Live(
            id: ConnectionID(rawValue: Self.uuid(&random)),
            subject: Int.random(in: 0 ..< subjects.count, using: &random),
            destination: destinations.randomElement(using: &random) ?? Places.thisMac(1),
            tool: tools.randomElement(using: &random) ?? .subjectItself,
            firstSeen: late ? max(0, time - Double(Int.random(in: 1 ... 15, using: &random))) : time,
            isStart: chance(70, &random),
            contact: ConnectionActivity.FirstContact(
                forActor: forActor,
                forMac: mac.randomElement(using: &random)
                    ?? .known(false)
            ),
            interval: chance(50, &random) ? nil : .seconds(Int.random(in: 1 ... 5, using: &random)),
            blind: chance(15, &random)
        )
        let kind = Int.random(in: 0 ..< 100, using: &random)
        if kind < 15 {
            connection.verdict = .stop
            connection.reason = [.lockdown, .never, nil].randomElement(using: &random).flatMap(\.self)
        } else if kind < 40 {
            connection.hold = try HoldFacts(
                id: #require(holds.randomElement(using: &random)),
                attempted: attempted(),
                outcome: .waiting
            )
            connection.verdict = .hold
            connection.reason = .scored
        } else {
            connection.verdict = [nil, .pass, .note].randomElement(using: &random).flatMap(\.self)
        }
        let ends = chance(35, &random)
        if !ends {
            live.append(connection)
        }
        return try record(connection, end: ends)
    }

    mutating func attempted() -> Observed<UInt64> {
        chance(20, &random) ? .unknown(.notReported) : .known(UInt64.random(in: 0 ... 5_000_000, using: &random))
    }

    /// A record of a connection as it stands now.
    mutating func record(_ connection: GeneratedStream.Live, end: Bool) throws -> ConnectionActivity {
        let bytes: Observed<ByteCounts> = if connection.blind {
            .unknown(.notCovered)
        } else if chance(15, &random) {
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
            end: end ? time : nil,
            firstContact: connection.contact,
            verdict: connection.verdict,
            reason: connection.reason,
            hold: connection.hold,
            interval: connection.interval
        )
    }
}
