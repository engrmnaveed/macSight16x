// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// What one connection adds to the burst it is in, kept so that it can be taken out again exactly when the connection
/// changes or moves.
///
/// Its sighting, tool, host and first contact are those of the connection's first record, which say what it was at
/// first sight (architecture §16.2, "Records"). Its counts are those of its latest record.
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
    let firstContact: ConnectionActivity.FirstContact
    var bytes: Observed<ByteCounts>
    var attempted: Observed<UInt64>?

    /// The share of a connection's first record.
    init(_ record: ConnectionActivity) {
        sighting = SightingMark(time: record.firstSeen, isStart: record.firstSeenIsStart, id: record.id)
        switch record.tool {
        case .subjectItself:
            tool = .subjectItself
        case let .named(name):
            tool = .named(ToolKey(bytes: Array(name.untrusted.utf8), isTruncated: name.isTruncated), name)
        case .notKnown:
            tool = .notKnown
        }
        host = record.destination.naming.boundHost
        firstContact = record.firstContact
        bytes = record.bytes
        attempted = record.hold?.attempted
    }

    /// The share with the counts of a later record of the same connection. A record with no hold keeps the amount the
    /// last hold tried to send.
    mutating func update(_ record: ConnectionActivity) {
        bytes = record.bytes
        if let hold = record.hold {
            attempted = hold.attempted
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
        case .service, .address, .thisMac:
            nil
        }
    }
}
