// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

extension BurstState {
    /// The burst as it stands, with how long it reads as talking (which needs the open connections' sightings).
    func burst(talking: Burst.Talking?) -> Burst {
        Burst(
            id: id,
            subject: subject,
            destination: destination,
            line: lineValue,
            connections: connections,
            untracked: untracked,
            bytes: bytesValue,
            firstSighting: earliest.sighting,
            newestSighting: newest.sighting,
            lastActivity: lastActivity,
            openConnections: openMembers.count,
            talking: talking,
            firstContact: Burst.FirstContacts(forActor: forActor.value, forMac: forMac.value),
            tools: Burst.Tools(
                named: tools.names,
                namedLeftOut: tools.leftOut,
                subjectItself: subjectItself,
                notKnown: toolNotKnown
            ),
            hosts: Burst.Hosts(named: hosts.names, leftOut: hosts.leftOut, notNamed: notNamed),
            seal: seal
        )
    }

    private var lineValue: Burst.Line {
        switch line {
        case .flowing:
            .flowing
        case let .stopped(reason):
            .stopped(reason: reason)
        case let .held(hold):
            .held(Burst.Hold(id: hold.id, outcome: hold.outcome, attempted: attemptedValue))
        }
    }

    /// The amount a hold's connections tried to send: known when known for each, and never for a line with none.
    private var attemptedValue: Observed<UInt64> {
        if let reason = attempted.unknown.reason {
            .unknown(reason)
        } else if connections == 0 {
            .unknown(.notReported)
        } else {
            .known(attempted.saturated)
        }
    }

    /// The bytes in all: known only when every connection ended with known counts, and the grouper followed each.
    /// Unknown with `notCovered` when a provider cannot count one of them at all; otherwise `notReported`, for a count
    /// a record lacked, a connection still open, one not followed, or a line with no connection left.
    private var bytesValue: Observed<ByteCounts> {
        if let reason = bytesUnknown.reason {
            return .unknown(reason)
        }
        guard openMembers.isEmpty, untracked == 0, connections > 0 else { return .unknown(.notReported) }
        return .known(ByteCounts(sent: UInt64(clamping: sent), received: UInt64(clamping: received)))
    }
}
