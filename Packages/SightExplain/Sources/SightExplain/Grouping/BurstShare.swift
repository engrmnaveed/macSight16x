// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What one connection adds to the burst it is in, kept so that it can be taken out again exactly when the connection
/// changes or moves.
///
/// Its tool and host are those of the record that placed it in the burst: its first record (which says what it was at
/// first sight, architecture §16.2, "Records"), or the record that moved it there, so that its host is always one of
/// the burst's destination. So is its first contact, but for a move that changes only the line: a connection that is
/// held or stopped keeps the first contact it had, since "new" is about its subject and its destination, which did not
/// change, and a later record need not repeat it (the lead's follow-up on merging the grouping). Another account's
/// connection has none to tell (`ConnectionActivity.shownFirstContact`). Its sighting is when it was placed: its first
/// sighting, or the moment of the record that moved it, which is never called a start (the lead's ruling W2). Its
/// counts, and what the policy decided for it, are those of its latest record. It is not known to be outbound once any
/// record of the connection, in this burst or one it moved from, did not say it was
/// (`ConnectionActivity.isKnownOutbound`), so that a line never says the subject reached out on the word of one record
/// when another said otherwise (ruling R3).
struct BurstShare: Sendable {
    /// A tool told apart by the bytes of its observed name, never by how the name displays.
    enum Tool: Equatable, Sendable {
        case subjectItself
        case named(ToolKey, ObservedString)
        case notKnown
    }

    /// The bytes of a tool's observed name, and whether the name was cut.
    struct ToolKey: Hashable, Sendable {
        let bytes: [UInt8]
        let isTruncated: Bool
    }

    let sighting: SightingMark
    let tool: Tool
    let host: HostName?
    private(set) var firstContact: ConnectionActivity.FirstContact
    var bytes: Observed<ByteCounts>
    /// Whether a record of the connection did not say that a process on this Mac opened it.
    private(set) var notKnownOutbound: Bool
    /// What the policy decided for the connection, by its latest record.
    private(set) var decision: Burst.Decision
    /// The facts the connection's records last gave of a hold, which a record with no hold keeps: what the burst's
    /// held line, and the amount the hold's connections tried to send, are made of.
    var hold: HoldFacts?
    /// Whether a gap in the connection stream started after the connection was first seen and before it was reported
    /// over (`Burst.acrossGap`). Kept through a later record and a move.
    var acrossGap = false

    /// The share of a connection's first record.
    init(_ record: ConnectionActivity) {
        self.init(record, at: SightingMark(time: record.firstSeen, isStart: record.firstSeenIsStart, id: record.id))
        hold = record.hold
    }

    /// The share of a connection that a later record moves to another burst, placed at that record's moment. A move
    /// that changes only the line (`keepsFirstContact`) keeps the first contact of the share it leaves.
    init(moving record: ConnectionActivity, from previous: BurstShare, keepsFirstContact: Bool) {
        self.init(record, at: SightingMark(time: record.latestActivity, isStart: false, id: record.id))
        hold = record.hold ?? previous.hold
        notKnownOutbound = notKnownOutbound || previous.notKnownOutbound
        acrossGap = previous.acrossGap
        if keepsFirstContact {
            firstContact = previous.firstContact
        }
    }

    private init(_ record: ConnectionActivity, at sighting: SightingMark) {
        self.sighting = sighting
        switch record.tool {
        case .subjectItself:
            tool = .subjectItself
        case let .named(name):
            tool = .named(ToolKey(bytes: Array(name.untrusted.utf8), isTruncated: name.isTruncated), name)
        case .notKnown:
            tool = .notKnown
        }
        host = record.destination.naming.boundHost
        firstContact = record.shownFirstContact
        bytes = record.bytes
        notKnownOutbound = !record.isKnownOutbound
        decision = Burst.Decision(record)
    }

    /// The share with the counts of a later record of the same connection. A record with no hold keeps the facts the
    /// last hold gave.
    mutating func update(_ record: ConnectionActivity) {
        bytes = record.bytes
        notKnownOutbound = notKnownOutbound || !record.isKnownOutbound
        decision = Burst.Decision(record)
        if let hold = record.hold {
            self.hold = hold
        }
    }
}

/// A first sighting, ordered by its time and then by the connection's identifier, so that ties break the same way
/// every time.
struct SightingMark: Equatable, Sendable {
    let time: Date
    let isStart: Bool
    let id: ConnectionID

    func isEarlier(than other: SightingMark) -> Bool {
        time < other.time || (time == other.time && id.rawValue < other.id.rawValue)
    }

    var sighting: Burst.Sighting {
        Burst.Sighting(time: time, isStart: isStart)
    }
}

extension Destination.Naming {
    /// The host tied to the address, if the destination has one.
    var boundHost: HostName? {
        switch self {
        case let .service(_, _, .known(bound)):
            bound.host
        case let .host(bound):
            bound.host
        case .service, .address, .thisMac, .notKept:
            nil
        }
    }
}
