// SPDX-License-Identifier: Apache-2.0

/// A type whose values may appear in the log in the clear, so that `privacy: .public` accepts it.
///
/// Conforming is the explicit step that lets a type be public in a `LogMessage`. Conform only a type whose every
/// value is a number, a flag or one of our own fixed cases. Never conform a type that can hold text from outside the
/// product: `String`, `Substring`, `Character` and `ObservedString` never conform, and `Scripts/check-logging.swift`
/// rejects a declaration that says they do.
public protocol PubliclyLoggable {}

extension Bool: PubliclyLoggable {}
extension Int: PubliclyLoggable {}
extension Int8: PubliclyLoggable {}
extension Int16: PubliclyLoggable {}
extension Int32: PubliclyLoggable {}
extension Int64: PubliclyLoggable {}
extension UInt: PubliclyLoggable {}
extension UInt8: PubliclyLoggable {}
extension UInt16: PubliclyLoggable {}
extension UInt32: PubliclyLoggable {}
extension UInt64: PubliclyLoggable {}
extension Double: PubliclyLoggable {}
extension Float: PubliclyLoggable {}

/// A literal in the source. It cannot be built from text read at run time.
extension StaticString: PubliclyLoggable {}
