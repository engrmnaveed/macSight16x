// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing a connection provider reports.
///
/// The record in `appeared` and `updated` is open: its `end` is `nil`. The record in `ended` is final: its `end`
/// is set. A record that does not match its event does not decode.
public enum ConnectionEvent: Sendable, Equatable {
    /// A connection the provider had not reported before.
    case appeared(ObservedConnection)
    /// A connection it reported before, with a fact that has changed. Never sent only to say it is still open.
    case updated(ObservedConnection)
    /// A connection that is over: its final record, with its end, its last sighting and its final counts.
    case ended(ObservedConnection)
    /// The provider could not observe for a while. Connections may have been missed between the gap's two
    /// times. Stored and shown as a gap, never as silence.
    case gap(ObservationGap)
}

extension ConnectionEvent: Codable {
    private enum Kind: String, Codable {
        case appeared
        case updated
        case ended
        case gap
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case connection
        case gap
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
        }
    }

    /// Encodes the event as its kind and that kind's payload.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .appeared(connection):
            try container.encode(Kind.appeared, forKey: .kind)
            try container.encode(connection, forKey: .connection)
        case let .updated(connection):
            try container.encode(Kind.updated, forKey: .kind)
            try container.encode(connection, forKey: .connection)
        case let .ended(connection):
            try container.encode(Kind.ended, forKey: .kind)
            try container.encode(connection, forKey: .connection)
        case let .gap(gap):
            try container.encode(Kind.gap, forKey: .kind)
            try container.encode(gap, forKey: .gap)
        }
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
                debugDescription: isFinal
                    ? "The record of an end event has an end."
                    : "The record of an appeared or updated event has no end."
            )
        }
        return connection
    }
}
