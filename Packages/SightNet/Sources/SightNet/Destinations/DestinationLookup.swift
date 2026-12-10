// SPDX-License-Identifier: Apache-2.0

/// What the knowledge base says about where a connection goes. A lookup always answers, and never throws: a host no
/// entry names is an answer of its own, never an error (destinations.md §6.4).
public enum DestinationLookup: Sendable, Hashable {
    /// The connection stays on this Mac, from its address alone, whatever name came with it.
    case thisMacOnly
    /// A service of the knowledge base.
    case service(DestinationMatch)
    /// A host name no service matches, with its registrable domain for grouping: `.notKnown` when the public suffix
    /// list was refused or not read, never `.none` in its place.
    case notRecognized(RegistrableDomain)
    /// An address with no name, and not this Mac.
    case bareAddress
    /// Text given as a name that is not a host name (destinations.md §2), so it was not looked up.
    case notAHostName
}
