// SPDX-License-Identifier: Apache-2.0

/// An input that holds a name, a host or an address, and so prints as a fixed placeholder, never as its parts.
///
/// Printing, interpolating or dumping one gives `placeholder` and shows no children, as `ObservedString` does, so a
/// log line or a failed test cannot show observed text by accident.
public protocol PlaceholderPrinting: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What printing gives, in angle brackets: "<subject>".
    static var placeholder: String { get }
}

public extension PlaceholderPrinting {
    /// The placeholder. The parts are never printed.
    var description: String {
        Self.placeholder
    }

    /// The placeholder. The parts are never printed.
    var debugDescription: String {
        Self.placeholder
    }

    /// An empty mirror, so that dumping a value does not print its parts.
    var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
