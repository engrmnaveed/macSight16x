// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore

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

    /// Link types (net/if_types.h) taken to be `other` as soon as an interface of the type appears, so the totals do
    /// not wait for System Configuration's answer. Most are software interfaces by their definition: loopback,
    /// tunnels and encapsulation, interfaces built from others (bridges, VLANs, bonds), packet taps and logs.
    /// `IFT_OTHER` is "none of the above" in the header; it is here because it is what macOS gives VPN tunnels and
    /// IPsec, and no port has been seen with it. System Configuration is still asked about every new interface, and
    /// its answer wins.
    static let presumedOtherLinkTypes: Set<UInt8> = Set([
        IFT_LOOP, IFT_OTHER, IFT_GIF, IFT_STF, IFT_FAITH, IFT_ENC, IFT_BRIDGE, IFT_L2VLAN, IFT_IEEE8023ADLAG,
        IFT_PKTAP, IFT_PFLOG, IFT_PFSYNC,
    ].map { UInt8($0) })

    /// Whether an interface of this link type may be a port, so that the totals wait for System Configuration's answer
    /// about it.
    static func mayBePort(linkType: UInt8) -> Bool {
        !presumedOtherLinkTypes.contains(linkType)
    }

    /// Each interface's kind: from System Configuration's answer for an interface it was asked about (`answered`,
    /// with its kinds by name in `listed`); `other` for a new interface whose link type is presumed other; unknown
    /// for a new interface that may be a port.
    static func kinds(
        of interfaces: [NetworkInterfaceCounters],
        answered: Set<ObservedString>,
        listed: [ObservedString: NetworkInterfaceKind]
    ) -> [ObservedString: Observed<NetworkInterfaceKind>] {
        var kinds: [ObservedString: Observed<NetworkInterfaceKind>] = [:]
        for interface in interfaces {
            if answered.contains(interface.name) {
                kinds[interface.name] = .known(NetworkInterfaceKind(
                    listed: listed[interface.name],
                    linkType: interface.linkType
                ))
            } else if mayBePort(linkType: interface.linkType) {
                kinds[interface.name] = .unknown(.notReported)
            } else {
                kinds[interface.name] = .known(.other)
            }
        }
        return kinds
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
