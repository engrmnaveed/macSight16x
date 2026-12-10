// SPDX-License-Identifier: Apache-2.0

/// A fact read from the system: the value, or the reason it could not be read.
/// A fact that could not be read is never shown as an empty value.
public enum Observation<Value: Sendable & Equatable>: Sendable, Equatable {
    /// The system answered.
    case read(Value)
    /// The system did not answer, and why.
    case notRead(ReadFailure)

    /// The value, or `nil` when it was not read.
    public var value: Value? {
        if case let .read(value) = self {
            return value
        }
        return nil
    }

    /// The reason it was not read, or `nil` when it was.
    public var failure: ReadFailure? {
        if case let .notRead(failure) = self {
            return failure
        }
        return nil
    }
}
