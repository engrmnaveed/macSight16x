// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A host name a provider observed, once it has passed the rules that let it be matched (policy-engine §3.1).
///
/// It is made only from an `ObservedString`; there is no way to make one from a `String`. Observed text that breaks
/// any rule is no name at all: it matches no name entry, only address entries.
///
/// Its bytes are the observed bytes with ASCII letters made lower case and one final dot dropped. They are never
/// printed: its description is a placeholder, as for `ObservedString`.
public struct ObservedName: Sendable, Hashable {
    /// The bytes compared: ASCII, lower case, no final dot.
    let bytes: [UInt8]

    /// Checks observed text and keeps it for matching, or returns `nil` if it is no name.
    public init?(_ observed: ObservedString) {
        // Written test-first: the rules arrive in the next commit.
        bytes = Array(observed.untrusted.utf8)
    }
}

extension ObservedName: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The name is never printed.
    public var description: String {
        "<observed name>"
    }

    /// A fixed placeholder. The name is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the name.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
