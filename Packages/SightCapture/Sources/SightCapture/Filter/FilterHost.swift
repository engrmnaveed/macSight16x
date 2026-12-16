// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The value of a `host:` term. A host is compared by the host rule, which ignores ASCII case by its nature, whether
/// it was written bare or quoted.
public enum FilterHost: Sendable, Hashable {
    /// A bare name, read by the observed rule (`HostName.init(_:)`): that name only.
    case name(HostName)
    /// A bare `*.` and a name: the name and every name under it, on label boundaries (`HostName.isWithin(_:)`).
    case domain(HostName)
    /// Text written in quotes, kept scalar by scalar. Text that is a host name by the observed rule is compared by
    /// the host rule; other text, which no host name can be, is compared exactly with the observed name.
    case quoted([Unicode.Scalar])
}

extension FilterHost: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The host is never printed.
    public var description: String {
        "<filter host>"
    }

    /// A fixed placeholder. The host is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a filter does not print the host.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
