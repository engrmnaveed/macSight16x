// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Burst {
    /// The programs that made a burst's connections.
    ///
    /// Tools are told apart by the bytes of their observed names, never by how the names display, and are kept in the
    /// order they first came, never sorted by name. Past `Configuration.tools`, a connection through another tool is
    /// counted in `namedLeftOut`, never dropped.
    struct Tools: Sendable, Equatable {
        /// The tools named, at most `Configuration.tools`, in the order they first came. Untrusted text.
        public let named: [ObservedString]

        /// Connections through a named tool that is not in `named`: a count of connections, not of tools.
        public let namedLeftOut: Int

        /// Connections the subject's own program made.
        public let subjectItself: Int

        /// Connections whose program is not known.
        public let notKnown: Int
    }

    /// The hosts a burst's connections were named by, through names tied to their addresses (never a claimed name).
    ///
    /// Hosts are told apart by their bytes and kept in the order they first came. Past `Configuration.hosts`, a
    /// connection to another host is counted in `leftOut`, never dropped.
    struct Hosts: Sendable, Equatable {
        /// The hosts named, at most `Configuration.hosts`, in the order they first came. Untrusted text.
        public let named: [HostName]

        /// Connections to a host that is not in `named`: a count of connections, not of hosts.
        public let leftOut: Int

        /// Connections with no host tied to their address: to a service found by its address alone, to an address
        /// with no name, or to this Mac.
        public let notNamed: Int
    }
}

extension Burst.Tools: PlaceholderPrinting {
    /// A fixed placeholder. The tools' names are never printed.
    public static let placeholder = "<burst tools>"
}

extension Burst.Hosts: PlaceholderPrinting {
    /// A fixed placeholder. The hosts are never printed.
    public static let placeholder = "<burst hosts>"
}
