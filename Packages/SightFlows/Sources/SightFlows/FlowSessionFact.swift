// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A fact of a session that has three states: a value, none, or not known. "No project" and "a project not known" are
/// two answers, and a reader says them differently, so the store keeps them apart (store.md §15.2).
public enum FlowSessionFact<Value> {
    /// The fact is known.
    case known(Value)
    /// It is known that there is none.
    case absent
    /// Whether there is one is not known, and why.
    case unknown(UnknownCode)
}

public extension FlowSessionFact {
    /// The value, or `nil` when there is none or it is not known.
    var value: Value? {
        guard case let .known(value) = self else { return nil }
        return value
    }

    /// The reason, or `nil` when the answer is known, "none" included.
    var unknownCode: UnknownCode? {
        guard case let .unknown(code) = self else { return nil }
        return code
    }

    /// Whether it is known that there is none.
    var isAbsent: Bool {
        guard case .absent = self else { return false }
        return true
    }

    /// Reads a fact from its columns, the value, the "none" flag and the reason, or refuses anything but exactly one of
    /// the three, or a reason no case has.
    init(value: Value?, isAbsent: Bool, unknownCode: Int64?) throws(FlowValueRefusal) {
        switch (value, isAbsent, unknownCode) {
        case let (value?, false, nil): self = .known(value)
        case (nil, true, nil): self = .absent
        case let (nil, false, code?): self = try .unknown(UnknownCode(code: code))
        default: throw .valueAndReasonDisagree
        }
    }
}

extension FlowSessionFact: Sendable where Value: Sendable {}
extension FlowSessionFact: Equatable where Value: Equatable {}
extension FlowSessionFact: Hashable where Value: Hashable {}

extension FlowSessionFact: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// Which state it is in. A value is never printed: it may be a path or a name.
    public var description: String {
        switch self {
        case .known: "known(<value>)"
        case .absent: "absent"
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
