// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// What a filter reads of a record, one fact for each key: `FilterConnection` gives a connection's, and a decoded
/// packet will give its own (filter-language.md §11).
///
/// A fact that may not be known is `Observed`, and why it is not makes no difference to a filter. An `Optional` inside
/// one says there is none: a connection known to have no session is not one whose session is not known.
public protocol FilterFacts: Sendable {
    /// The names of who made it, for `actor:`.
    var actor: Observed<FilterActorNames> { get }

    /// The process's name, for `process:`.
    var processName: Observed<ObservedString> { get }

    /// The process number, for `pid:`.
    var pid: Observed<Int32> { get }

    /// The agent session's project name, for `session:`, or `nil` when it belongs to no session.
    var session: Observed<ObservedString?> { get }

    /// The other end's name, for `host:`.
    var hostName: Observed<ObservedString> { get }

    /// The other end's address, for `address:`, or `nil` when it has none, as a frame that carries no IP has none.
    var farAddress: Observed<FilterFarEnd<InternetAddress>?> { get }

    /// The other end's port, for `port:`, or `nil` when it has none.
    var farPort: Observed<FilterFarEnd<UInt16>?> { get }

    /// Which way it went, for `dir:`.
    var direction: Observed<Direction> { get }

    /// Whether it used a protocol at any layer, for `protocol:`.
    func uses(_ value: FilterProtocol) -> Observed<Bool>

    /// Which kind of record it is, with the facts only that kind has.
    var kind: FilterRecordKind { get }
}

/// The kinds of record a filter reads, each with the facts of the keys that belong to it alone.
public enum FilterRecordKind: Sendable {
    /// A connection.
    case connection(FilterConnection)
    /// A packet, with its length on the wire in bytes, for `length:`.
    case packet(length: Observed<UInt64>)
}

/// The names an actor goes by. `actor:` matches either.
public struct FilterActorNames: Sendable, Hashable {
    /// The name the row shows. Untrusted.
    public let shown: ObservedString

    /// The identifier of the actor's registry entry, or `nil` when it has none.
    public let identifier: ObservedString?

    /// Makes an actor's names.
    public init(shown: ObservedString, identifier: ObservedString?) {
        self.shown = shown
        self.identifier = identifier
    }
}

/// The far end of a record, or the two ends of a packet when its direction is not known and either may be the far one.
public enum FilterFarEnd<Value: Sendable & Hashable>: Sendable, Hashable {
    /// The far end.
    case one(Value)
    /// Either of these.
    case either(Value, Value)

    /// What a test says of the far end: with two that may be it, an answer only when both give it.
    func answer(_ test: (Value) -> Bool) -> FilterAnswer {
        switch self {
        case let .one(value):
            return FilterAnswer(test(value))
        case let .either(first, second):
            let holds = test(first)
            return holds == test(second) ? FilterAnswer(holds) : .notKnown
        }
    }
}
