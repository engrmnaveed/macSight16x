// SPDX-License-Identifier: Apache-2.0

import Darwin

/// What kind of network port an interface is. Decides which interfaces the totals count.
///
/// The kind comes from System Configuration's list of the Mac's network ports, the ones a person can set up in
/// System Settings, and its type for each (`SCNetworkInterfaceGetInterfaceType`), plus the cellular link type in the
/// interface MIB. An interface System Configuration does not list is `other`: loopback, tunnels such as a VPN's,
/// bridges, Apple's peer-to-peer interfaces, and the interfaces of virtual machines.
public enum NetworkInterfaceKind: String, Sendable, Codable, CaseIterable {
    /// A Wi-Fi port.
    case wifi
    /// A wired Ethernet port, including Thunderbolt, USB adapters and a phone shared over USB.
    case wired
    /// A cellular modem.
    case cellular
    /// Anything else: loopback, a tunnel, a bridge, a VLAN, a bond, a peer-to-peer or virtual interface.
    case other

    /// Whether the interface's traffic counts toward the totals. Only ports count, so traffic that passes through a
    /// tunnel, a bridge, a VLAN or a bond is counted once, on the port that carries it.
    public var countsTowardTotals: Bool {
        self != .other
    }

    /// Link types (net/if_types.h) that are never a Wi-Fi, wired or cellular port: loopback, tunnels, bridges, VLANs,
    /// bonds, and packet taps and logs. Each carries traffic that a port carries too, or none that leaves the Mac. An
    /// interface of one of these types is `other` as soon as it appears; any other type waits for System
    /// Configuration's answer.
    static let neverPortLinkTypes: Set<UInt8> = Set([
        IFT_LOOP, IFT_OTHER, IFT_GIF, IFT_STF, IFT_FAITH, IFT_ENC, IFT_BRIDGE, IFT_L2VLAN, IFT_IEEE8023ADLAG,
        IFT_PKTAP, IFT_PFLOG, IFT_PFSYNC,
    ].map { UInt8($0) })

    /// Whether an interface of this link type could be a port, so that its kind has to wait for System Configuration.
    static func mayBePort(linkType: UInt8) -> Bool {
        !neverPortLinkTypes.contains(linkType)
    }

    /// The kind of an interface, from System Configuration's kind for its name (`nil` when it does not list the
    /// interface) and its link type in the interface MIB (`ifi_type`, net/if_types.h).
    init(listed: NetworkInterfaceKind?, linkType: UInt8) {
        if linkType == UInt8(IFT_CELLULAR) {
            self = .cellular
        } else {
            self = listed ?? .other
        }
    }
}
