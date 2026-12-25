// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// One thing a process provider reports, under the stream contract on `ProcessProvider`.
///
/// The record in `appeared` and `changed` is running: its `exit` is `nil`. The record in `exited` is final: its
/// `exit` is set. A record that does not match its event is refused, encoding and decoding alike.
///
/// The coding here is for tests and for moving events inside the app. It is not a stored or wire form: it carries no
/// version, so a store or an XPC payload wraps events in a versioned form of its own (M2-02, M2-07).
public enum ProcessEvent: Sendable, Equatable {
    /// A process the provider had not reported before: one it found running, or one it saw start. Inside a resync,
    /// one it reports again as it stands.
    case appeared(ObservedProcess)
    /// A process it reported before, with a fact that has changed. A process that replaces its program keeps its
    /// key and is reported this way. Never sent only to say it is still running.
    case changed(ObservedProcess)
    /// A process that is gone: its final record, with its exit and its last sighting.
    case exited(ObservedProcess)
    /// The provider could not observe for a while, or this subscriber fell behind. Processes may have been missed
    /// between the gap's two times. Stored and shown as a gap, never as silence.
    case gap(ObservationGap)
    /// The end of the resync that follows a gap with the reason `subscriberFellBehind`. A process the subscriber
    /// held as running before that gap that the resync neither reported again nor ended exited inside the gap.
    case resynchronized
    /// The first pass over the signatures is over at this moment: every process the provider found running when it
    /// began to observe is gone, has no path to ask by, has a signature the stream has reported, or runs a program
    /// whose signature could not be read. Until it is told, an agent may run that nobody can know as one yet.
    ///
    /// Told once in a stream, outside its runs, after every other event of its moment, and again right after the marker
    /// of each resync that follows, which may have thrown it away.
    case firstPassEnded(Date)
}

extension ProcessEvent: Codable {
    private enum Kind: String, Codable {
        case appeared
        case changed
        case exited
        case gap
        case resynchronized
        case firstPassEnded
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case process
        case gap
        case moment
    }

    /// Decodes an event from its kind and that kind's payload.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .appeared:
            self = try .appeared(Self.record(in: container, isFinal: false))
        case .changed:
            self = try .changed(Self.record(in: container, isFinal: false))
        case .exited:
            self = try .exited(Self.record(in: container, isFinal: true))
        case .gap:
            self = try .gap(container.decode(ObservationGap.self, forKey: .gap))
        case .resynchronized:
            self = .resynchronized
        case .firstPassEnded:
            self = try .firstPassEnded(container.decode(Date.self, forKey: .moment))
        }
    }

    /// Encodes the event as its kind and that kind's payload. A record that does not match its event is refused.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .appeared(process):
            try Self.encode(process, as: .appeared, isFinal: false, in: &container)
        case let .changed(process):
            try Self.encode(process, as: .changed, isFinal: false, in: &container)
        case let .exited(process):
            try Self.encode(process, as: .exited, isFinal: true, in: &container)
        case let .gap(gap):
            try container.encode(Kind.gap, forKey: .kind)
            try container.encode(gap, forKey: .gap)
        case .resynchronized:
            try container.encode(Kind.resynchronized, forKey: .kind)
        case let .firstPassEnded(moment):
            try container.encode(Kind.firstPassEnded, forKey: .kind)
            try container.encode(moment, forKey: .moment)
        }
    }

    private static func encode(
        _ process: ObservedProcess,
        as kind: Kind,
        isFinal: Bool,
        in container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        guard (process.exit != nil) == isFinal else {
            throw EncodingError.invalidValue(
                process,
                EncodingError.Context(
                    codingPath: container.codingPath + [CodingKeys.process],
                    debugDescription: mismatch(isFinal: isFinal)
                )
            )
        }
        try container.encode(kind, forKey: .kind)
        try container.encode(process, forKey: .process)
    }

    /// The record of an event, which has an exit exactly when the event is an exit.
    private static func record(
        in container: KeyedDecodingContainer<CodingKeys>,
        isFinal: Bool
    ) throws -> ObservedProcess {
        let process = try container.decode(ObservedProcess.self, forKey: .process)
        guard (process.exit != nil) == isFinal else {
            throw DecodingError.dataCorruptedError(
                forKey: .process,
                in: container,
                debugDescription: Self.mismatch(isFinal: isFinal)
            )
        }
        return process
    }

    private static func mismatch(isFinal: Bool) -> String {
        isFinal ? "The record of an exit event has an exit." : "The record of an appeared or changed event has no exit."
    }
}
