// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import SightPolicy

/// One burst as the grouper keeps it while it is not closed: its key, its identity, and running counts that a
/// connection can be added to and taken out of again.
///
/// Its class of line is its key's, never a record's: a connection keeps a stricter line than its later records say
/// (`BurstKey.Line.movesTo(_:)`), so the record that opens a burst can say less than its key.
struct BurstState: Sendable {
    let id: BurstID
    let key: BurstKey
    let destination: Destination
    var subject: BurstSubject
    /// For a held line, its hold's latest facts: those a record of a connection in it last gave for that hold.
    var hold: HoldFacts?
    var seal: Burst.Seal?

    var connections = 0
    var untracked = 0
    var openMembers: Set<ConnectionID> = []
    var sent: UInt128 = 0
    var received: UInt128 = 0
    var bytesUnknown = BurstTally.Unknown()
    var attempted = BurstTally.Sum()
    var forActor = BurstTally.Fact()
    var forMac = BurstTally.Fact()
    var tools: NameTally<BurstShare.ToolKey, ObservedString>
    var subjectItself = 0
    var toolNotKnown = 0
    var notKnownOutbound = 0
    var decisions = BurstTally.Decisions()
    var hosts: NameTally<HostName, HostName>
    var notNamed = 0
    /// The opener's port while every record placed in the burst has given it, else not known (`Burst.remotePort`).
    var remotePort: Observed<UInt16>
    var earliest: SightingMark
    var newest: SightingMark
    var lastActivity: Date

    /// When the burst's quiet starts: its last activity, or for a held line the end of a later gap inside it, since
    /// quiet is counted only while the stream observes.
    var quietFrom: Date

    /// Whether a gap in the connection stream fell inside a held line while it took connections.
    var gapInside = false

    /// Whether the quiet queue holds an entry for this burst. At most one at a time.
    var quietScheduled = false

    /// A burst opened by a connection, which is not counted in it yet (`admit(_:from:)` counts it).
    init(
        id: BurstID,
        key: BurstKey,
        opener record: ConnectionActivity,
        share: BurstShare,
        configuration: BurstGrouper.Configuration
    ) {
        self.id = id
        self.key = key
        destination = record.destination
        remotePort = record.remotePort
        subject = BurstSubject(record.subject)
        if case let .held(id) = key.line, share.hold?.id == id {
            hold = share.hold
        }
        tools = NameTally(limit: configuration.tools)
        hosts = NameTally(limit: configuration.hosts)
        earliest = share.sighting
        newest = share.sighting
        lastActivity = record.latestActivity
        quietFrom = lastActivity
    }

    /// Whether this is a held line, which neither its span nor a gap seals.
    var isHeld: Bool {
        key.line.kind == .held
    }

    /// When the burst's span runs out: M after its first sighting.
    func spanDeadline(_ configuration: BurstGrouper.Configuration) -> Date {
        earliest.time.adding(configuration.span)
    }

    /// When its quiet runs out, if nothing in it is open by then: Q after its last activity, or after the end of a
    /// later gap inside a held line.
    func quietDeadline(_ configuration: BurstGrouper.Configuration) -> Date {
        quietFrom.adding(configuration.quiet)
    }

    /// Whether a connection placed at `time` joins it, by its span and its quiet: less than M after its first sighting
    /// unless it is a held line, and no more than Q after its last activity unless a connection in it is still open.
    func accepts(_ time: Date, _ configuration: BurstGrouper.Configuration) -> Bool {
        (isHeld || time < spanDeadline(configuration))
            && (!openMembers.isEmpty || time <= quietDeadline(configuration))
    }

    /// Whether every connection in it would still have been placed less than M after its first sighting if one more
    /// were placed at `time` (the lead's ruling W4): always, unless `time` is before its first sighting.
    func keepsSpan(with time: Date, _ configuration: BurstGrouper.Configuration) -> Bool {
        time >= earliest.time || newest.time < time.adding(configuration.span)
    }

    /// The seal that comes first: its quiet, if nothing in it is open and it runs out strictly before the span or it
    /// is a held line, or else its span.
    func dueSeal(_ configuration: BurstGrouper.Configuration) -> Burst.Seal {
        let span = spanDeadline(configuration)
        let quiet = quietDeadline(configuration)
        if openMembers.isEmpty, isHeld || quiet < span {
            return Burst.Seal(reason: .quiet, time: quiet)
        }
        return Burst.Seal(reason: .span, time: span)
    }

    /// Counts a connection that comes into the burst, and the record that brings it.
    mutating func admit(_ share: BurstShare, from record: ConnectionActivity) {
        count(share, 1)
        if share.sighting.isEarlier(than: earliest) {
            earliest = share.sighting
        }
        if newest.isEarlier(than: share.sighting) {
            newest = share.sighting
        }
        note(record)
    }

    /// Takes in what a record of a connection in the burst says of the burst: its activity, its subject's basis, and
    /// the hold's outcome.
    mutating func note(_ record: ConnectionActivity) {
        lastActivity = max(lastActivity, record.latestActivity)
        quietFrom = max(quietFrom, record.latestActivity)
        subject.note(record.subject)
        // Two ports, or one connection with none, and no port is known for the burst; it stays so.
        if remotePort != record.remotePort {
            remotePort = .unknown(.notReported)
        }
        if case let .held(id) = key.line, let hold = record.hold, hold.id == id {
            self.hold = hold
        }
    }

    /// Takes in a later record of a connection in the burst: its share as it was, then as it is.
    mutating func replace(_ before: BurstShare, with after: BurstShare, from record: ConnectionActivity) {
        count(before, -1)
        count(after, 1)
        note(record)
    }

    /// Adds a connection's share (`step` 1) or takes it out (`step` -1).
    mutating func count(_ share: BurstShare, _ step: Int) {
        connections += step
        countBytes(share.bytes, step)
        if let amount = share.hold?.attempted {
            attempted.count(amount, step)
        }
        forActor.count(share.firstContact.forActor, step)
        forMac.count(share.firstContact.forMac, step)
        if share.notKnownOutbound {
            notKnownOutbound += step
        }
        decisions.count(share.decision, step)
        countTool(share.tool, step)
        if let host = share.host {
            if step > 0 {
                hosts.add(host, host)
            } else {
                hosts.remove(host)
            }
        } else {
            notNamed += step
        }
    }

    private mutating func countBytes(_ bytes: Observed<ByteCounts>, _ step: Int) {
        switch bytes {
        case let .known(counts) where step > 0:
            sent += UInt128(counts.sent)
            received += UInt128(counts.received)
        case let .known(counts):
            sent -= UInt128(counts.sent)
            received -= UInt128(counts.received)
        case let .unknown(reason):
            bytesUnknown.count(reason, step)
        }
    }

    private mutating func countTool(_ tool: BurstShare.Tool, _ step: Int) {
        switch tool {
        case .subjectItself:
            subjectItself += step
        case let .named(key, name) where step > 0:
            tools.add(key, name)
        case let .named(key, _):
            tools.remove(key)
        case .notKnown:
            toolNotKnown += step
        }
    }
}

extension Date {
    /// This time moved on by a length of time.
    func adding(_ duration: Duration) -> Date {
        let parts = duration.components
        return addingTimeInterval(Double(parts.seconds) + Double(parts.attoseconds) / 1e18)
    }
}
