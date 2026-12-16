// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing a connection provider reports, under the stream contract on `ConnectionProvider`.
///
/// The record in `appeared` and `updated` is open: its `end` is `nil`. The record in `ended` is final: its `end`
/// is set. A record that does not match its event is refused, encoding and decoding alike.
///
/// The coding here is for tests and for moving events inside the app. It is not a stored or wire form: it carries no
/// version, so a store or an XPC payload wraps events in a versioned form of its own (M2-02, M2-07).
public enum ConnectionEvent: Sendable, Equatable {
    /// A connection the provider had not reported before, or, inside a resync, one it reports again as it stands.
    case appeared(ObservedConnection)
    /// A connection it reported before, with a fact that has changed, whether it is still sighted among them. Never
    /// sent only to say it is still open.
    case updated(ObservedConnection)
    /// A connection that is over: its final record, with its end, its last sighting and its final counts.
    case ended(ObservedConnection)
    /// The provider could not observe for a while, or this subscriber fell behind. Connections may have been missed
    /// between the gap's two times. Stored and shown as a gap, never as silence.
    case gap(ObservationGap)
    /// The end of the resync that follows a gap with the reason `subscriberFellBehind`. A connection the subscriber
    /// held open before that gap that the resync neither reported again nor ended ended inside the gap.
    case resynchronized
    /// For a provider that looks at intervals: a look completed at this moment, and every event of it came before.
    /// A reader moves the latest look it knows of by this event alone, so it is never ahead of the events it has
    /// taken. One a look for each subscriber, never one a connection: not a heartbeat. Not about any connection.
    case lookedAt(Date)
}

extension ConnectionEvent: Codable {
    private enum Kind: String, Codable {
        case appeared
        case updated
        case ended
        case gap
        case resynchronized
        case looked
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case connection
        case gap
        case moment
    }

    /// Decodes an event from its kind and that kind's payload.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .appeared:
            self = try .appeared(Self.record(in: container, isFinal: false))
        case .updated:
            self = try .updated(Self.record(in: container, isFinal: false))
        case .ended:
            self = try .ended(Self.record(in: container, isFinal: true))
        case .gap:
            self = try .gap(container.decode(ObservationGap.self, forKey: .gap))
        case .resynchronized:
            self = .resynchronized
        case .looked:
            self = try .lookedAt(container.decode(Date.self, forKey: .moment))
        }
    }

    /// Encodes the event as its kind and that kind's payload. A record that does not match its event is refused.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .appeared(connection):
            try Self.encode(connection, as: .appeared, isFinal: false, in: &container)
        case let .updated(connection):
            try Self.encode(connection, as: .updated, isFinal: false, in: &container)
        case let .ended(connection):
            try Self.encode(connection, as: .ended, isFinal: true, in: &container)
        case let .gap(gap):
            try container.encode(Kind.gap, forKey: .kind)
            try container.encode(gap, forKey: .gap)
        case .resynchronized:
            try container.encode(Kind.resynchronized, forKey: .kind)
        case let .lookedAt(moment):
            try container.encode(Kind.looked, forKey: .kind)
            try container.encode(moment, forKey: .moment)
        }
    }

    private static func encode(
        _ connection: ObservedConnection,
        as kind: Kind,
        isFinal: Bool,
        in container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        guard (connection.end != nil) == isFinal else {
            throw EncodingError.invalidValue(
                connection,
                EncodingError.Context(
                    codingPath: container.codingPath + [CodingKeys.connection],
                    debugDescription: mismatch(isFinal: isFinal)
                )
            )
        }
        try container.encode(kind, forKey: .kind)
        try container.encode(connection, forKey: .connection)
    }

    /// The record of an event, which has an end exactly when the event is an end.
    private static func record(
        in container: KeyedDecodingContainer<CodingKeys>,
        isFinal: Bool
    ) throws -> ObservedConnection {
        let connection = try container.decode(ObservedConnection.self, forKey: .connection)
        guard (connection.end != nil) == isFinal else {
            throw DecodingError.dataCorruptedError(
                forKey: .connection,
                in: container,
                debugDescription: Self.mismatch(isFinal: isFinal)
            )
        }
        return connection
    }

    private static func mismatch(isFinal: Bool) -> String {
        isFinal ? "The record of an end event has an end." : "The record of an appeared or updated event has no end."
    }
}
