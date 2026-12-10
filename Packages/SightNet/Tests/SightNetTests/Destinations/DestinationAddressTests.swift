// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightNet
import Testing

/// What the lookup gives for the far end of a connection: this Mac only from the address alone, whatever name comes
/// with it; otherwise the name, or a bare address (destinations.md §6.4).
@Suite("Knowledge base lookup by address")
struct DestinationAddressTests {
    /// A far end's address, the name that came with it, the flow's direction, and the answer.
    struct AddressCase: Sendable, CustomTestStringConvertible {
        let name: String
        let address: InternetAddress
        let text: String?
        let direction: Direction
        let expected: String

        init(_ name: String, _ address: InternetAddress, _ text: String?, _ direction: Direction, _ expected: String) {
            self.name = name
            self.address = address
            self.text = text
            self.direction = direction
            self.expected = expected
        }

        var testDescription: String {
            name
        }
    }

    static let addresses: [AddressCase] = [
        AddressCase("IPv4 loopback with a known name", .ipv4(127, 0, 0, 1), "code.example", .outbound, "this Mac only"),
        AddressCase("IPv4 loopback with no name", .ipv4(127, 0, 0, 1), nil, .outbound, "this Mac only"),
        AddressCase("the end of IPv4 loopback, inbound", .ipv4(127, 255, 255, 254), nil, .inbound, "this Mac only"),
        AddressCase(
            "IPv6 loopback with a known name",
            .ipv6(high: 0, low: 1),
            "api.code.example",
            .outbound,
            "this Mac only"
        ),
        AddressCase(
            "IPv4-mapped loopback",
            .ipv6(high: 0, low: 0xFFFF_7F00_0001),
            "code.example",
            .outbound,
            "this Mac only"
        ),
        AddressCase("loopback with text that is no name", .ipv4(127, 0, 0, 1), "a..b", .outbound, "this Mac only"),
        AddressCase(
            "the unspecified address, outbound",
            .ipv4(0, 0, 0, 0),
            "code.example",
            .outbound,
            "this Mac only"
        ),
        AddressCase("the unspecified IPv6 address, outbound", .ipv6(high: 0, low: 0), nil, .outbound, "this Mac only"),
        AddressCase(
            "the unspecified address as an inbound source, with no name",
            .ipv4(0, 0, 0, 0),
            nil,
            .inbound,
            "bare address"
        ),
        AddressCase(
            "the unspecified address as an inbound source, with a name",
            .ipv4(0, 0, 0, 0),
            "code.example",
            .inbound,
            "example-code-host via code.example"
        ),
        AddressCase(
            "another address with a known name",
            .ipv4(203, 0, 113, 7),
            "code.example",
            .outbound,
            "example-code-host via code.example"
        ),
        AddressCase("another address with no name", .ipv4(203, 0, 113, 7), nil, .outbound, "bare address"),
        AddressCase(
            "another IPv6 address with no name",
            .ipv6(high: 0x2001_0DB8_0000_0000, low: 1),
            nil,
            .inbound,
            "bare address"
        ),
        AddressCase(
            "another address named localhost",
            .ipv4(203, 0, 113, 7),
            "localhost",
            .outbound,
            "not recognized, (none)"
        ),
        AddressCase(
            "another address with text that is no name",
            .ipv4(203, 0, 113, 7),
            "code.example:443",
            .outbound,
            "not a host name"
        ),
        AddressCase(
            "the IPv4-compatible form of loopback, another address",
            .ipv6(high: 0, low: 0x7F00_0001),
            nil,
            .outbound,
            "bare address"
        ),
    ]

    @Test(arguments: addresses)
    func `this Mac only comes from the address alone and wins over any name`(_ item: AddressCase) {
        let lookup = DestinationLookupTests.knowledge.lookUp(
            farEnd: item.address,
            name: item.text.map(ObservedString.init),
            direction: item.direction
        )

        #expect(DestinationLookupTests.answer(lookup) == item.expected, "\(item.name)")
    }
}
