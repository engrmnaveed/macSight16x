// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
@testable import SightVitals
import SystemConfiguration
import Testing

struct NetworkInterfaceKindTests {
    @Test(arguments: [
        (kSCNetworkInterfaceTypeIEEE80211 as String, NetworkInterfaceKind.wifi),
        (kSCNetworkInterfaceTypeEthernet as String, .wired),
        (kSCNetworkInterfaceTypeWWAN as String, .cellular),
        (kSCNetworkInterfaceTypeBond as String, .other),
        (kSCNetworkInterfaceTypeVLAN as String, .other),
        (kSCNetworkInterfaceTypePPP as String, .other),
        (kSCNetworkInterfaceTypeIPSec as String, .other),
        (kSCNetworkInterfaceType6to4 as String, .other),
        ("Bridge", .other),
        ("", .other),
    ])
    func `types from System Configuration map to kinds`(type: String, kind: NetworkInterfaceKind) {
        #expect(NetworkKindReader.kind(systemConfigurationType: type) == kind)
    }

    /// An interface's listing in System Configuration, its link type, and the kind they make.
    struct Listing: Sendable {
        let listed: NetworkInterfaceKind?
        let linkType: Int32
        let kind: NetworkInterfaceKind
    }

    @Test(arguments: [
        // Listed ports keep their listed kind.
        Listing(listed: .wifi, linkType: IFT_ETHER, kind: .wifi),
        Listing(listed: .wired, linkType: IFT_ETHER, kind: .wired),
        Listing(listed: .other, linkType: IFT_BRIDGE, kind: .other),
        // A cellular link is cellular whether or not it is listed.
        Listing(listed: nil, linkType: IFT_CELLULAR, kind: .cellular),
        Listing(listed: .other, linkType: IFT_CELLULAR, kind: .cellular),
    ])
    func `an interface's kind comes from its listing and its link type`(listing: Listing) {
        #expect(NetworkInterfaceKind(listed: listing.listed, linkType: UInt8(listing.linkType)) == listing.kind)
    }

    @Test(arguments: [
        IFT_LOOP,
        IFT_OTHER,
        IFT_GIF,
        IFT_STF,
        IFT_BRIDGE,
        IFT_L2VLAN,
        IFT_IEEE8023ADLAG,
        IFT_PKTAP,
        IFT_ETHER
    ])
    func `an interface System Configuration does not list is other`(linkType: Int32) {
        #expect(NetworkInterfaceKind(listed: nil, linkType: UInt8(linkType)) == .other)
    }

    @Test func `a list with a Wi-Fi, wired or cellular port is an answer`() {
        let kinds = NetworkKindReader.kinds(of: [
            (name: "en0", type: kSCNetworkInterfaceTypeIEEE80211 as String),
            (name: "en1", type: kSCNetworkInterfaceTypeEthernet as String),
            (name: "bridge0", type: "Bridge"),
        ])
        #expect(kinds == .known([
            ObservedString("en0"): .wifi,
            ObservedString("en1"): .wired,
            ObservedString("bridge0"): .other,
        ]))
    }

    @Test func `a list with no Wi-Fi, wired or cellular port is no answer`() {
        #expect(NetworkKindReader.kinds(of: []) == .unknown(.notReported))
        #expect(NetworkKindReader.kinds(of: [(name: "bridge0", type: "Bridge")]) == .unknown(.notReported))
    }

    @Test(arguments: [
        IFT_LOOP, IFT_OTHER, IFT_GIF, IFT_STF, IFT_BRIDGE, IFT_L2VLAN, IFT_IEEE8023ADLAG, IFT_PKTAP,
    ])
    func `loopback, tunnels, bridges, VLANs, bonds and packet taps are presumed other`(linkType: Int32) {
        #expect(!NetworkInterfaceKind.mayBePort(linkType: UInt8(linkType)))
    }

    @Test(arguments: [IFT_ETHER, IFT_CELLULAR, IFT_IEEE1394, IFT_PPP, 0x47])
    func `an Ethernet, cellular or unnamed link type waits for System Configuration`(linkType: Int32) {
        #expect(NetworkInterfaceKind.mayBePort(linkType: UInt8(linkType)))
    }

    @Test func `each interface's kind comes from the answer, or from its link type while it is new`() {
        let interfaces = [
            NetworkFixtures.interface("en0", received: 0, sent: 0),
            NetworkFixtures.interface("vmenet0", received: 0, sent: 0),
            NetworkFixtures.interface("en7", received: 0, sent: 0),
            NetworkFixtures.interface("utun4", linkType: IFT_OTHER, received: 0, sent: 0),
            NetworkFixtures.interface("pdp_ip0", linkType: IFT_CELLULAR, received: 0, sent: 0),
        ]
        let kinds = NetworkInterfaceKind.kinds(
            of: interfaces,
            answered: [ObservedString("en0"), ObservedString("vmenet0")],
            listed: [ObservedString("en0"): .wifi, ObservedString("en7"): .wired]
        )
        #expect(kinds == [
            // Answered: listed, and not listed.
            ObservedString("en0"): .known(.wifi),
            ObservedString("vmenet0"): .known(.other),
            // New: one that may be a port waits, even if an older answer listed its name; a tunnel does not.
            ObservedString("en7"): .unknown(.notReported),
            ObservedString("utun4"): .known(.other),
            ObservedString("pdp_ip0"): .unknown(.notReported),
        ])
    }

    @Test func `an answer that a presumed-other interface is a port wins`() {
        let modem = [NetworkFixtures.interface("en9", linkType: IFT_OTHER, received: 0, sent: 0)]
        #expect(NetworkInterfaceKind
            .kinds(of: modem, answered: [], listed: [:]) == [ObservedString("en9"): .known(.other)])
        let answered = NetworkInterfaceKind.kinds(
            of: modem,
            answered: [ObservedString("en9")],
            listed: [ObservedString("en9"): .wired]
        )
        #expect(answered == [ObservedString("en9"): .known(.wired)])
    }

    @Test func `only ports count toward the totals`() {
        #expect(NetworkInterfaceKind.allCases.filter(\.countsTowardTotals) == [.wifi, .wired, .cellular])
    }
}
