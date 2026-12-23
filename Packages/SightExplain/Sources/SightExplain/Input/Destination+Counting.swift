// SPDX-License-Identifier: Apache-2.0

import SightNet

public extension Destination {
    /// What a count of the places an actor reached makes of one place.
    enum Counted: Sendable, Hashable {
        /// A service: it has a name.
        case service
        /// An address with no name, which may be one of a service already counted. An IPv4-mapped IPv6 address is the
        /// IPv4 address it carries.
        case address(InternetAddress)
        /// Not kept, so it is in no count of places (`../decisions.md` #98).
        case notKept
    }
}

public extension Destination.Naming {
    /// What a count of services makes of the place (the lead's ruling on the Agents list's feed): the one rule, for
    /// every row of the list and for a session's page.
    ///
    /// A place with a name is a service, as the copy guide's own list of a session's services has it: one the knowledge
    /// base recognizes, a host name tied to the address, a port of this Mac. An address with no name is none, whatever
    /// name a program claimed for it: three addresses may be one service, so they are counted apart, as addresses.
    var counted: Destination.Counted {
        switch self {
        case .service, .host, .thisMac: .service
        case let .address(address, _): .address(address.ipv4MappedAsIPv4)
        case .notKept: .notKept
        }
    }
}

extension Destination.Counted: PlaceholderPrinting {
    /// A fixed placeholder. The address is never printed.
    public static let placeholder = "<counted place>"
}
