// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing a connection provider reports.
public enum ConnectionEvent: Sendable, Equatable {
    /// A connection the provider had not reported before.
    case appeared(ObservedConnection)
    /// A connection it reported before, with what it knows now.
    case updated(ObservedConnection)
    /// A connection that is over, and how the provider learned it.
    case ended(ConnectionID, ConnectionEnd)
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
        case id
        case end
        case gap
    }

    /// Decodes an event from its kind and that kind's payload.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .appeared:
            self = try .appeared(container.decode(ObservedConnection.self, forKey: .connection))
        case .updated:
            self = try .updated(container.decode(ObservedConnection.self, forKey: .connection))
        case .ended:
            self = try .ended(
                container.decode(ConnectionID.self, forKey: .id),
                container.decode(ConnectionEnd.self, forKey: .end)
            )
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
        case let .ended(id, end):
            try container.encode(Kind.ended, forKey: .kind)
            try container.encode(id, forKey: .id)
            try container.encode(end, forKey: .end)
        case let .gap(gap):
            try container.encode(Kind.gap, forKey: .kind)
            try container.encode(gap, forKey: .gap)
        }
    }
}
