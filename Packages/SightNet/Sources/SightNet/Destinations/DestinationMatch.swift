// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A host the knowledge base names: the service, the domain of it that matched, and whether that domain is shared.
public struct DestinationMatch: Sendable, Hashable {
    /// The service.
    public let service: DestinationService

    /// The service's domain the host is, or is under: the longest of every service's domains that matched.
    public let matchedDomain: HostName

    /// Whether the host was matched through a name many customers share, or through a domain that could not be
    /// checked against the public suffix list. Such a match says who serves the host, not whose content it is: screens
    /// show the host at every depth, and a scope on the service's category never reaches it (destinations.md §6.4).
    public let isShared: Bool
}
