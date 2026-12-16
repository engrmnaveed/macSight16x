// SPDX-License-Identifier: Apache-2.0

/// A value that holds observed data (a path, a name, a host or an address), and so prints as a fixed placeholder.
///
/// Printing, interpolating or dumping one gives `placeholder` and shows no children, as `ObservedString` does, so a
/// log line or a failed test cannot show what was observed (hard rule 4).
public protocol RedactedPrinting: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// What printing gives, in angle brackets: "<destination key>".
    static var placeholder: String { get }
}

public extension RedactedPrinting {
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
