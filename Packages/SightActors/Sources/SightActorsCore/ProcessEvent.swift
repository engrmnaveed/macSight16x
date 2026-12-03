// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing a process provider reports.
public enum ProcessEvent: Sendable, Equatable {
    /// A process the provider had not reported before: one it found running, or one it saw start.
    case appeared(ObservedProcess)
    /// A process it reported before, with what it knows now. A process that replaces its program keeps its
    /// key and is reported this way.
    case changed(ObservedProcess)
    /// A process that is gone, and how the provider learned it.
    case exited(ProcessKey, ProcessExit)
    /// The provider could not observe for a while. Processes may have been missed between the gap's two
    /// times. Stored and shown as a gap, never as silence.
    case gap(ObservationGap)
}

extension ProcessEvent: Codable {
    private enum Kind: String, Codable {
        case appeared
        case changed
        case exited
        case gap
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case process
        case key
        case exit
        case gap
    }

    /// Decodes an event from its kind and that kind's payload.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .appeared:
            self = try .appeared(container.decode(ObservedProcess.self, forKey: .process))
        case .changed:
            self = try .changed(container.decode(ObservedProcess.self, forKey: .process))
        case .exited:
            self = try .exited(
                container.decode(ProcessKey.self, forKey: .key),
                container.decode(ProcessExit.self, forKey: .exit)
            )
        case .gap:
            self = try .gap(container.decode(ObservationGap.self, forKey: .gap))
        }
    }

    /// Encodes the event as its kind and that kind's payload.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .appeared(process):
            try container.encode(Kind.appeared, forKey: .kind)
            try container.encode(process, forKey: .process)
        case let .changed(process):
            try container.encode(Kind.changed, forKey: .kind)
            try container.encode(process, forKey: .process)
        case let .exited(key, exit):
            try container.encode(Kind.exited, forKey: .kind)
            try container.encode(key, forKey: .key)
            try container.encode(exit, forKey: .exit)
        case let .gap(gap):
            try container.encode(Kind.gap, forKey: .kind)
            try container.encode(gap, forKey: .gap)
        }
    }
}
