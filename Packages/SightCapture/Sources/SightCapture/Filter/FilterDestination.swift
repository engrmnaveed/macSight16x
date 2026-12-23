// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Where a connection went, as its row may show it and in no other form. `FilterConnection` takes it from the caller
/// and never reads the record's own host, address or port, so a filter and its count cannot tell what the row does not.
public enum FilterDestination: Sendable, Hashable {
    /// What the row shows. Each part the row leaves out is not known here either, whatever the record holds: another
    /// account's connection has an address and no name (docs/decisions.md #62). A name is the one the row shows,
    /// whoever gave it.
    case shown(hostName: Observed<ObservedString>, address: Observed<InternetAddress>, port: Observed<UInt16>)

    /// A destination that is not kept, a browser's (docs/decisions.md #98). Nothing of it is known to any key.
    case notKept

    /// The name of the other end.
    var hostName: Observed<ObservedString> {
        switch self {
        case let .shown(hostName, _, _): hostName
        case .notKept: .unknown(.notReported)
        }
    }

    /// The address of the other end.
    var address: Observed<InternetAddress> {
        switch self {
        case let .shown(_, address, _): address
        case .notKept: .unknown(.notReported)
        }
    }

    /// The port of the other end. A record of neither TCP nor UDP has the number 0 where it has no port.
    var port: Observed<UInt16> {
        switch self {
        case let .shown(_, _, port): port
        case .notKept: .unknown(.notReported)
        }
    }
}

extension FilterDestination: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. Names, addresses and ports are never printed.
    public var description: String {
        "<filter destination>"
    }

    /// A fixed placeholder. Names, addresses and ports are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print them.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
