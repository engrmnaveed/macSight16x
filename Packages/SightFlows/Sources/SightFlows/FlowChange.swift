// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// One change the pipeline hands the store, in the order the pipeline met them.
public enum FlowChange: Sendable, Hashable {
    /// A connection's first record: a new row.
    case opened(FlowOpening)
    /// A later record of a connection already opened, its final one included: the facts that may change are replaced.
    /// What a record says at first sight (its first sighting, process, transport and direction) and its attribution and
    /// first contact stay as they were.
    case updated(FlowFacts)
    /// An open connection the store ends inside a gap: one a resync neither restated nor ended, or one a run left open.
    case endedInsideGap(FlowEndInsideGap)
    /// The one revision of a provisional attribution: while the connection is open, and after its end only to take back
    /// where it went.
    case revised(FlowRevision)
}

extension FlowChange: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<flow change>"
}

/// An open connection ended inside a gap: its end is the gap's end, not exact, and its final counts are not known.
public struct FlowEndInsideGap: Sendable, Hashable {
    /// The connection.
    public let connection: ConnectionID

    /// The gap it ended inside.
    public let gap: ObservationGap

    /// Why its counts are not known: `notCovered` where its run's coverage of bytes is unavailable, else
    /// `notReported`. A last count is never kept as final.
    public let bytes: UnknownCode

    /// The last sighting to write, for a connection the provider's looks still saw: the latest look at or before the
    /// gap's start. `nil` keeps the stored one.
    public let lastSeen: Date?

    /// Makes the change, or refuses a gap whose reason never ends a connection, counts "not kept", or a last sighting
    /// after the gap's start or that is not a number. Only two gaps end connections inside them: a start's
    /// `notRunning`, for what the run before left open, and a resync's `subscriberFellBehind`, for what the resync
    /// neither restated nor ended. After the provider's own gaps the stream goes on and what was open stays open.
    public init(
        connection: ConnectionID,
        gap: ObservationGap,
        bytes: UnknownCode,
        lastSeen: Date?
    ) throws(FlowValueRefusal) {
        try FlowTime.check(gap.from, gap.to)
        if let lastSeen {
            try FlowTime.check(lastSeen)
        }
        try Self.check(gap: gap, bytes: bytes, lastSeen: lastSeen)
        self.connection = connection
        self.gap = gap
        self.bytes = bytes
        self.lastSeen = lastSeen
    }

    /// The end the store writes: the gap's end, not exact, inside the gap.
    public var end: FlowEnd {
        // The gap's end passed `FlowTime.check` when this was made, and an end inside a gap that is not exact is never
        // refused, so it needs no check here.
        FlowEnd(insideGapAt: gap.to)
    }

    private static func check(gap: ObservationGap, bytes: UnknownCode, lastSeen: Date?) throws(FlowValueRefusal) {
        guard gap.reason == .notRunning || gap.reason == .subscriberFellBehind else { throw .gapCannotEndFlow }
        guard bytes != .notKept else { throw .bytesReasonDoesNotFit }
        guard (lastSeen ?? gap.from) <= gap.from else { throw .lastSeenAfterGapStart }
    }
}

extension FlowEnd {
    /// An end inside a gap at a time already checked: never exact.
    init(insideGapAt time: Date) {
        self.time = time
        isExact = false
        isInsideGap = true
    }
}

/// The one revision of a provisional attribution: the final answer, marked revised, and whether the far end is kept.
public struct FlowRevision: Sendable, Hashable {
    /// The connection.
    public let connection: ConnectionID

    /// The answer that replaces it: the final one, or an earlier one that names a browser.
    public let attribution: FlowAttribution

    /// Whether Sight keeps where this connection goes, now that it is known who made it. `false` for a browser outside
    /// a session, and for a program that may be one: what the store has of the far end is then cleared by the write
    /// that changes the actor. `true` never brings back a far end that was not kept before.
    public let keepsFarEnd: Bool

    /// Makes a revision, or refuses an answer not marked revised. It is never still provisional: `FlowAttribution`
    /// refuses both flags at once. Whether the far end is kept has no default, so that no caller can leave it unsaid.
    public init(
        connection: ConnectionID,
        attribution: FlowAttribution,
        keepsFarEnd: Bool
    ) throws(FlowValueRefusal) {
        guard attribution.joinFlags.contains(.revised) else { throw .revisionNotMarked }
        self.connection = connection
        self.attribution = attribution
        self.keepsFarEnd = keepsFarEnd
    }
}

extension FlowRevision: RedactedPrinting {
    /// A fixed placeholder. Nothing observed is printed.
    public static let placeholder = "<revision>"
}
