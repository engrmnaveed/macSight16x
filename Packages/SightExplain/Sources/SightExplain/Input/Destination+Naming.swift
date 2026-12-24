// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import SightPolicy

public extension Destination {
    /// How a destination is named: the one thing a sentence says about where a connection went.
    enum Naming: Sendable, Equatable {
        /// A service the knowledge base recognizes, by its key and its validated name, and the host that led to it.
        ///
        /// The adapter makes this case only from evidence tied to the address: a name tied to it (`BoundName`) or the
        /// address itself. A service found only by a claimed name is `address` with a `claim`. The host is unknown
        /// when the address alone led to the service and the connection named nothing.
        case service(ServiceKey, name: ServiceName, host: Observed<BoundName>)

        /// A host the knowledge base does not recognize, named by something tied to the address. It reads as the host.
        case host(BoundName)

        /// An address with no name tied to it. `nameUnknown` says why: `notCovered` where names are not covered at all,
        /// so that a sentence has the address alone; `notReported` where the name is hidden or the connection named
        /// none ("an address Sight doesn't recognize").
        case address(InternetAddress, nameUnknown: UnknownReason)

        /// An address of this Mac, read from the address alone and never from a name: a connection to loopback reads
        /// "This Mac only" whatever name it carries. `name` is the service the knowledge base names for the port, such
        /// as Postgres, or `nil` when it names none.
        case thisMac(name: ServiceName?, port: Observed<UInt16>)

        /// Sight had it and keeps nothing of it: where a browser connected, outside an agent's or a bot's session
        /// (`../decisions.md` #98, "live only"), or a program that could not be told from one in time. So it does not
        /// say that the program is a browser. It is not a gap in what Sight saw, so it never reads as not recognized,
        /// not named or not known, and nothing says whether two such connections went to one place.
        case notKept
    }
}

extension Destination.Naming: PlaceholderPrinting {
    /// A fixed placeholder. The host and the address are never printed.
    public static let placeholder = "<destination naming>"
}
