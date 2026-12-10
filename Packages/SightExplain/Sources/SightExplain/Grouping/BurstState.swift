// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet
import SightPolicy

/// One burst as the grouper keeps it while it is not closed: its key, its identity, and running counts that a
/// connection can be added to and taken out of again.
struct BurstState: Sendable {
    /// The class of line with what a record last said of it: for a held line, the hold's latest facts.
    enum Line: Sendable {
        case flowing
        case held(HoldFacts)
        case stopped(ReasonCode?)

        init(_ record: ConnectionActivity) {
            if let hold = record.hold {
                self = .held(hold)
            } else if record.verdict == .stop {
                self = .stopped(record.reason)
            } else {
                self = .flowing
            }
        }

        var key: BurstKey.Line {
            switch self {
            case .flowing: .flowing
            case let .held(hold): .held(hold.id)
            case let .stopped(reason): .stopped(reason)
            }
        }
    }

    let id: BurstID
    let key: BurstKey
    let destination: Destination
    var subject: Subject
    var line: Line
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
    var hosts: NameTally<HostName, HostName>
    var notNamed = 0
    var earliest: SightingMark
    var newest: SightingMark
    var lastActivity: Date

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
        subject = record.subject
        line = Line(record)
        tools = NameTally(limit: configuration.tools)
        hosts = NameTally(limit: configuration.hosts)
        earliest = share.sighting
        newest = share.sighting
        lastActivity = record.latestActivity
    }

    /// When the burst's span runs out: M after its first sighting.
    func spanDeadline(_ configuration: BurstGrouper.Configuration) -> Date {
        earliest.time.adding(configuration.span)
    }

    /// When its quiet runs out, if nothing in it is open by then: Q after its last activity.
    func quietDeadline(_ configuration: BurstGrouper.Configuration) -> Date {
        lastActivity.adding(configuration.quiet)
    }

    /// Whether a connection first seen at `firstSeen` joins it: less than M after its first sighting, and no more than
    /// Q after its last activity unless a connection in it is still open.
    func accepts(_ firstSeen: Date, _ configuration: BurstGrouper.Configuration) -> Bool {
        firstSeen < spanDeadline(configuration)
            && (!openMembers.isEmpty || firstSeen <= quietDeadline(configuration))
    }

    /// The seal that comes first: its quiet, if nothing in it is open and it runs out strictly before the span, or
    /// else its span.
    func dueSeal(_ configuration: BurstGrouper.Configuration) -> Burst.Seal {
        let span = spanDeadline(configuration)
        let quiet = quietDeadline(configuration)
        if openMembers.isEmpty, quiet < span {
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

    /// Takes in what a record of a connection in the burst says of the burst: its activity, the subject as it is now,
    /// and the hold's outcome.
    mutating func note(_ record: ConnectionActivity) {
        lastActivity = max(lastActivity, record.latestActivity)
        subject = record.subject
        if case let .held(current) = line, let hold = record.hold, hold.id == current.id {
            line = .held(hold)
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
        if let amount = share.attempted {
            attempted.count(amount, step)
        }
        forActor.count(share.firstContact.forActor, step)
        forMac.count(share.firstContact.forMac, step)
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
