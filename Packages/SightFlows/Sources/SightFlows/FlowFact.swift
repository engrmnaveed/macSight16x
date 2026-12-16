// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A fact as the store keeps it: a value, or no value and the reason (`UnknownCode`).
///
/// It is `Observed` with Sight's own third reason, `notKept`. There is no default and no zero: an unknown fact has a
/// reason and no value, so the store writes it as a NULL beside its reason and never as a value.
public enum FlowFact<Value> {
    /// The fact is known.
    case known(Value)
    /// The fact is not known, and why.
    case unknown(UnknownCode)
}

public extension FlowFact {
    /// The fact as a provider reported it.
    init(_ observed: Observed<Value>) {
        switch observed {
        case let .known(value): self = .known(value)
        case let .unknown(reason): self = .unknown(UnknownCode(reason))
        }
    }

    /// Reads a fact from its two columns, the value and the reason, or refuses a pair that has both or neither, or a
    /// reason no case has.
    init(value: Value?, unknownCode: Int64?) throws(FlowValueRefusal) {
        switch (value, unknownCode) {
        case let (value?, nil): self = .known(value)
        case let (nil, code?): self = try .unknown(UnknownCode(code: code))
        default: throw .valueAndReasonDisagree
        }
    }

    /// The fact as `Observed`, or `nil` when it was not kept: `Observed` has no reason for that, so a reader says it
    /// in words of its own.
    var observed: Observed<Value>? {
        switch self {
        case let .known(value): .known(value)
        case let .unknown(code): code.reason.map { .unknown($0) }
        }
    }

    /// The value, for the store's value column, or `nil` when the fact is not known.
    var value: Value? {
        switch self {
        case let .known(value): value
        case .unknown: nil
        }
    }

    /// The reason, for the store's reason column, or `nil` when the fact is known.
    var unknownCode: UnknownCode? {
        switch self {
        case .known: nil
        case let .unknown(code): code
        }
    }

    /// Whether the fact is known.
    var isKnown: Bool {
        value != nil
    }

    /// Changes a known value and leaves an unknown one unknown, with its reason.
    func map<Result, Failure: Error>(_ transform: (Value) throws(Failure) -> Result) throws(Failure)
        -> FlowFact<Result>
    {
        switch self {
        case let .known(value): try .known(transform(value))
        case let .unknown(code): .unknown(code)
        }
    }
}

extension FlowFact: Sendable where Value: Sendable {}
extension FlowFact: Equatable where Value: Equatable {}
extension FlowFact: Hashable where Value: Hashable {}

extension FlowFact: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Whether the fact is known, or its reason. A value is never printed: it may be an address or a name.
    public var description: String {
        switch self {
        case .known: "known(<value>)"
        case let .unknown(code): "unknown(\(code))"
        }
    }

    /// The same as `description`.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a fact does not print its value.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
