// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The registrable domain of a host: the part of the name its owner registered.
public enum RegistrableDomain: Sendable, Hashable {
    /// The host's public suffix and one label more. It may be the host itself.
    case domain(HostName)
    /// The host is itself a public suffix, or has one label, so it has none.
    case none
    /// The public suffix list was refused or not read, so whether the host has one is not known.
    case notKnown
}
