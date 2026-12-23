// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet

/// Which protocols a packet has and which it is known not to have, from its layers. Any other is not known: its bytes
/// may be there with no decoder to read them, or not be here at all.
struct PacketProtocols: Sendable, Hashable {
    private var used: Set<FilterProtocol>
    private var ruledOut: Set<FilterProtocol>

    /// The protocols that tell where a packet went: the family of its address, and those that go with one family or to
    /// one place alone.
    private static let tellingWhere: Set<FilterProtocol> = [.ipv4, .ipv6, .icmp, .icmpv6, .mdns, .dhcp]

    /// The protocols up to a packet's transport. Decoding that came to the transport has read them all.
    private static let upToTransport: Set<FilterProtocol> = [
        .ethernet, .arp, .ipv4, .ipv6, .icmp, .icmpv6, .tcp, .udp,
    ]

    /// Reads them from a packet's layers. When its address is held back, so are the protocols that would tell of it,
    /// and so is whether the packet was read to its end. That tells of it too: a decoder that reads one of those
    /// protocols comes to the end, and of two packets of one length, one of each family, only one can have no data.
    init(of tree: LayerTree, showsAddress: Bool) {
        let path = tree.path
        used = Set(path.compactMap(\.kind.filterProtocol))
        ruledOut = Self.ruledOut(by: path, isWhole: showsAddress && tree.missingBytes == 0).subtracting(used)
        if !showsAddress {
            used.subtract(Self.tellingWhere)
            ruledOut.subtract(Self.tellingWhere)
        }
    }

    /// Whether the packet has this protocol.
    func uses(_ value: FilterProtocol) -> Observed<Bool> {
        if used.contains(value) {
            return .known(true)
        }
        return ruledOut.contains(value) ? .known(false) : .unknown(.notReported)
    }

    /// The protocols that cannot be there, given those on the path. `isWhole` says that every byte was kept
    /// and that this may be told.
    private static func ruledOut(by path: [Layer], isWhole: Bool) -> Set<FilterProtocol> {
        // Nothing runs over ARP.
        if path.contains(where: { $0.kind == .arp }) {
            return Set(FilterProtocol.allCases)
        }
        guard let transport = path.lazy.compactMap(\.kind.transport).first else {
            // What an IP packet holds was not read, but it is no ARP frame.
            return path.contains { $0.kind == .ipv4 || $0.kind == .ipv6 } ? [.arp] : []
        }
        // Read to the end: every layer was decoded and is all here, so none of them carries bytes that are not.
        if isWhole, path.allSatisfy({ $0.condition == .decoded && $0.missingBytes == .known(0) }) {
            return Set(FilterProtocol.allCases)
        }
        return upToTransport.union(FilterProtocol.allCases.filter { $0.isRuledOut(over: transport) })
    }
}

extension FilterProtocol {
    /// Whether nothing that runs over this transport has the protocol. The same for a connection and for a packet.
    func isRuledOut(over transport: Transport) -> Bool {
        switch self {
        case .tcp: transport != .tcp
        case .udp: transport != .udp
        // Carried by UDP only.
        case .mdns, .dhcp, .quic: transport != .udp
        // Beside TCP and UDP, not within them.
        case .icmp, .icmpv6: transport != .other
        // Beside IP, where there are no transports.
        case .arp: true
        case .ethernet, .ipv4, .ipv6, .dns, .tls, .http: false
        }
    }
}

private extension LayerKind {
    /// The word for it in a filter, or `nil` for bytes that were not decoded.
    var filterProtocol: FilterProtocol? {
        switch self {
        case .ethernet: .ethernet
        case .arp: .arp
        case .ipv4: .ipv4
        case .ipv6: .ipv6
        case .icmp: .icmp
        case .icmpv6: .icmpv6
        case .tcp: .tcp
        case .udp: .udp
        case .dhcp: .dhcp
        case .http: .http
        case .data: nil
        }
    }

    /// Which transport it is, or `nil` for a layer below or above one.
    var transport: Transport? {
        switch self {
        case .tcp: .tcp
        case .udp: .udp
        case .icmp, .icmpv6: .other
        case .ethernet, .arp, .ipv4, .ipv6, .dhcp, .http, .data: nil
        }
    }
}
