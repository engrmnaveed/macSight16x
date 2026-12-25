// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet

/// What a subscriber's buffer needs to know of the events of one stream: which record an event reports open or
/// closed, the moment it reports, and how to make the gap and the marker that bracket a resync. Both streams' events
/// conform, so one buffer serves both (`SubscriberBuffer`).
public protocol StreamEvent: Sendable, Equatable {
    /// What identifies one record of the stream for its whole life.
    associatedtype RecordID: Hashable, Sendable

    /// The record this event reports open: an `appeared`, an `updated` or a `changed`.
    var openedRecord: RecordID? { get }

    /// The record this event reports closed, with its final record: an `ended` or an `exited`.
    var closedRecord: RecordID? { get }

    /// The moment the event reports: a record's last sighting, the end of a closed one, a completed look's moment, or
    /// that of the look the first pass was over with.
    /// `nil` for a gap or the marker. The buffer takes the latest of these as the floor the next gap starts from.
    var reportedMoment: Date? { get }

    /// The gap this event reports, if it is one.
    var reportedGap: ObservationGap? { get }

    /// Whether this is the marker that ends a resync.
    var isMarker: Bool { get }

    /// A gap event.
    static func gap(_ gap: ObservationGap) -> Self

    /// The marker that ends a resync.
    static var marker: Self { get }
}

extension ConnectionEvent: StreamEvent {
    public var openedRecord: ConnectionID? {
        switch self {
        case let .appeared(connection), let .updated(connection): connection.id
        case .ended, .gap, .resynchronized, .lookedAt: nil
        }
    }

    public var closedRecord: ConnectionID? {
        if case let .ended(connection) = self {
            return connection.id
        }
        return nil
    }

    public var reportedMoment: Date? {
        switch self {
        // An update that says a connection is no longer sighted carries its last real sighting: not checked against
        // the stream's moments, it still raises the floor for what follows.
        case let .appeared(connection), let .updated(connection): connection.lastSeen
        case let .ended(connection): connection.end?.time ?? connection.lastSeen
        case let .lookedAt(moment): moment
        case .gap, .resynchronized: nil
        }
    }

    public var reportedGap: ObservationGap? {
        if case let .gap(gap) = self {
            return gap
        }
        return nil
    }

    public var isMarker: Bool {
        self == .resynchronized
    }

    public static var marker: ConnectionEvent {
        .resynchronized
    }
}

extension ProcessEvent: StreamEvent {
    public var openedRecord: ProcessKey? {
        switch self {
        case let .appeared(process), let .changed(process): process.key
        case .exited, .gap, .resynchronized, .firstPassEnded: nil
        }
    }

    public var closedRecord: ProcessKey? {
        if case let .exited(process) = self {
            return process.key
        }
        return nil
    }

    public var reportedMoment: Date? {
        switch self {
        case let .appeared(process), let .changed(process): process.lastSeen
        case let .exited(process): process.exit?.time ?? process.lastSeen
        case let .firstPassEnded(moment): moment
        case .gap, .resynchronized: nil
        }
    }

    public var reportedGap: ObservationGap? {
        if case let .gap(gap) = self {
            return gap
        }
        return nil
    }

    public var isMarker: Bool {
        self == .resynchronized
    }

    public static var marker: ProcessEvent {
        .resynchronized
    }
}
