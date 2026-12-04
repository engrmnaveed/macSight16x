// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore
@testable import SightVitals
import Testing

struct NetworkInterfaceFactsTests {
    typealias Fixture = NetworkFixtures

    static let interfaces = [
        Fixture.interface("en0", received: 1, sent: 1),
        Fixture.interface("lo0", linkType: IFT_LOOP, received: 1, sent: 1),
        Fixture.interface("gif0", linkType: IFT_GIF, received: 0, sent: 0, isUp: false),
    ]

    static func address(_ text: String) -> NetworkAddress {
        NetworkAddress(text)
    }

    static let addresses: [ObservedString: NetworkAddressReader.Addresses] = [
        ObservedString("en0"): .init(
            ipv4: [Self.address("192.0.2.10")],
            ipv6: [Self.address("fe80::1"), Self.address("2001:db8::10")]
        ),
        ObservedString("lo0"): .init(
            ipv4: [Self.address("127.0.0.1")],
            ipv6: [Self.address("::1"), Self.address("fe80::1")]
        ),
    ]

    @Test func `each interface gets its kind, state and addresses, in the order listed`() {
        let facts = NetworkInterfaceFacts.list(
            interfaces: Self.interfaces,
            listed: .known([ObservedString("en0"): .wifi]),
            addresses: Self.addresses
        )

        #expect(facts == [
            NetworkInterfaceFacts(
                name: ObservedString("en0"),
                kind: .known(.wifi),
                isUp: true,
                ipv4Addresses: [NetworkAddress("192.0.2.10")],
                ipv6Addresses: [NetworkAddress("fe80::1"), NetworkAddress("2001:db8::10")]
            ),
            NetworkInterfaceFacts(
                name: ObservedString("lo0"),
                kind: .known(.other),
                isUp: true,
                ipv4Addresses: [NetworkAddress("127.0.0.1")],
                ipv6Addresses: [NetworkAddress("::1"), NetworkAddress("fe80::1")]
            ),
            NetworkInterfaceFacts(
                name: ObservedString("gif0"),
                kind: .known(.other),
                isUp: false,
                ipv4Addresses: [],
                ipv6Addresses: []
            ),
        ])
    }

    @Test func `the kind is unknown when System Configuration did not answer`() {
        let facts = NetworkInterfaceFacts.list(
            interfaces: Self.interfaces,
            listed: .unknown(.notReported),
            addresses: Self.addresses
        )
        #expect(facts.map(\.kind) == Array(repeating: .unknown(.notReported), count: 3))
    }

    @Test func `facts survive coding`() throws {
        let facts = NetworkInterfaceFacts.list(
            interfaces: Self.interfaces,
            listed: .known([:]),
            addresses: Self.addresses
        )
        let decoded = try JSONDecoder().decode([NetworkInterfaceFacts].self, from: JSONEncoder().encode(facts))
        #expect(decoded == facts)
    }

    @Test func `printing or dumping facts shows neither the name nor the addresses`() {
        let facts = NetworkInterfaceFacts.list(
            interfaces: Self.interfaces,
            listed: .known([:]),
            addresses: Self.addresses
        )
        var dumped = ""
        dump(facts, to: &dumped)
        for text in [String(describing: facts), String(reflecting: facts), "\(facts)", dumped] {
            #expect(!text.contains("en0"))
            #expect(!text.contains("192.0.2"))
            #expect(!text.contains("2001:db8"))
            #expect(!text.contains("fe80"))
            #expect(!text.contains("127.0.0.1"))
        }
        #expect(String(describing: NetworkAddress("192.0.2.10")) == "<address>")
    }

    @Test func `an address codes as its text`() throws {
        let data = try JSONEncoder().encode([NetworkAddress("2001:db8::10")])
        #expect(String(bytes: data, encoding: .utf8) == #"["2001:db8::10"]"#)
        #expect(try JSONDecoder().decode([NetworkAddress].self, from: data) == [NetworkAddress("2001:db8::10")])
    }
}
