// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// A port number as the 4× detail strip's Port field shows it (B4, copy guide §2): its digits, never grouped as a
/// count, and never a value that cannot be right.
struct SightFormatterPortTests {
    /// Ports as people write them: the digits alone, with no grouping, whatever the locale.
    @Test(arguments: [
        (1, "1"), (22, "22"), (443, "443"), (5432, "5432"), (8787, "8787"), (49152, "49152"), (65535, "65535"),
    ] as [(Int, String)])
    func `a port is its digits, ungrouped`(value: Int, expected: String) {
        #expect(Fixture.usEnglish.port(value) == expected)
        #expect(Fixture.formatter("de_DE").port(value) == expected)
        #expect(Fixture.formatter("ar_EG").port(value) == expected)
    }

    /// Zero is no port, and nothing past 16 bits or below zero is one: the placeholder, never "0".
    @Test(arguments: [0, -1, 65536, 70000, Int.max, Int.min])
    func `a value that cannot be a port shows the placeholder`(value: Int) {
        #expect(Fixture.usEnglish.port(value) == SightFormatter.placeholder)
    }

    /// A far end as one text: the address as it was written from its bytes, then ":" and the port, an IPv6 address in
    /// square brackets before a port (RFC 3986 §3.2.2).
    @Test(arguments: [
        EndpointCase(address: "203.0.113.77", isIPv6: false, port: 443, text: "203.0.113.77:443"),
        EndpointCase(address: "203.0.113.77", isIPv6: false, port: 1, text: "203.0.113.77:1"),
        EndpointCase(address: "127.0.0.1", isIPv6: false, port: 5432, text: "127.0.0.1:5432"),
        EndpointCase(address: "2001:db8::7", isIPv6: true, port: 443, text: "[2001:db8::7]:443"),
        EndpointCase(address: "fe80::1", isIPv6: true, port: 22, text: "[fe80::1]:22"),
        EndpointCase(address: "::1", isIPv6: true, port: 65535, text: "[::1]:65535"),
        EndpointCase(address: "64:ff9b::192.0.2.1", isIPv6: true, port: 443, text: "[64:ff9b::192.0.2.1]:443"),
    ])
    func `an endpoint is its address and its port, an IPv6 address in brackets`(sample: EndpointCase) {
        let (address, isIPv6, port) = (sample.address, sample.isIPv6, sample.port)
        #expect(Fixture.usEnglish.endpoint(address: address, isIPv6: isIPv6, port: port) == sample.text)
        #expect(Fixture.formatter("de_DE").endpoint(address: address, isIPv6: isIPv6, port: port) == sample.text)
    }

    /// An address as its caller wrote it from its bytes, its family, a port, and the text of the endpoint.
    struct EndpointCase: Sendable, CustomTestStringConvertible {
        let address: String
        let isIPv6: Bool
        let port: Int
        let text: String

        var testDescription: String {
            text
        }
    }

    /// A port that cannot be right is left out with its colon, and an IPv6 address is then not bracketed: never ":0".
    @Test(arguments: [0, -1, 65536, Int.max])
    func `an endpoint with a port that cannot be right is its address alone`(port: Int) {
        #expect(Fixture.usEnglish.endpoint(address: "203.0.113.77", isIPv6: false, port: port) == "203.0.113.77")
        #expect(Fixture.usEnglish.endpoint(address: "2001:db8::7", isIPv6: true, port: port) == "2001:db8::7")
    }

    /// Every port a 16-bit number can hold is shown as its own digits, and only 0 is refused.
    @Test func `every port from 1 to 65535 is its own digits`() {
        let formatter = Fixture.usEnglish
        for value in 1 ... 65535 where formatter.port(value) != String(value) {
            Issue.record("port \(value) reads \(formatter.port(value))")
            return
        }
    }
}
