// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One interface as the interface MIB reported it at one read: its name, link type, whether it is up, and its 64-bit
/// byte counters. An interface is known by its name only: indexes are reused as interfaces come and go.
struct NetworkInterfaceCounters: Sendable, Equatable {
    /// The interface's name, such as `en0`. Untrusted text.
    let name: ObservedString

    /// The link type (`ifi_type`, net/if_types.h), such as `IFT_ETHER` or `IFT_LOOP`.
    let linkType: UInt8

    /// Whether the interface is up (`IFF_UP`).
    let isUp: Bool

    /// Bytes received since the interface was attached (`ifi_ibytes`).
    let received: UInt64

    /// Bytes sent since the interface was attached (`ifi_obytes`).
    let sent: UInt64
}
