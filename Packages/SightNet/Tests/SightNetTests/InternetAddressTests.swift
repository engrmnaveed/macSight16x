// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightNet
import Testing

struct InternetAddressTests {
    let documentationV6: [UInt8] = [0x20, 0x01, 0x0D, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10]

    @Test func `an IPv4 address is its four bytes`() {
        let address = InternetAddress.ipv4(203, 0, 113, 10)
        #expect(address.family == .ipv4)
        #expect(address.octets == [203, 0, 113, 10])
        #expect(InternetAddress(octets: [203, 0, 113, 10]) == address)
    }

    @Test func `an IPv6 address is its sixteen bytes, most significant first`() {
        let address = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 0x10)
        #expect(address.family == .ipv6)
        #expect(address.octets == documentationV6)
        #expect(InternetAddress(octets: documentationV6) == address)
    }

    @Test(arguments: [0, 1, 3, 5, 15, 17, 32])
    func `bytes of any other length are not an address`(count: Int) {
        #expect(InternetAddress(octets: [UInt8](repeating: 1, count: count)) == nil)
    }

    @Test func `the same bytes in the two families are different addresses`() {
        let short = InternetAddress.ipv4(0, 0, 0, 1)
        let long = InternetAddress.ipv6(high: 0, low: 1)
        #expect(short != long)
        #expect(Set([short, long]).count == 2)
    }

    @Test func `an address is coded as its bytes`() throws {
        let data = try JSONEncoder().encode(InternetAddress.ipv4(203, 0, 113, 10))
        #expect(String(data: data, encoding: .utf8) == "[203,0,113,10]")
    }

    @Test func `an address survives coding unchanged`() throws {
        for address in [InternetAddress.ipv4(198, 51, 100, 255), .ipv6(high: .max, low: 0x2001_0DB8)] {
            #expect(try Coding.throughJSON(address) == address)
            #expect(try Coding.throughPropertyList(address) == address)
        }
    }

    @Test(arguments: ["[]", "[1,2,3]", "[1,2,3,4,5]", "[256,0,0,1]", "\"203.0.113.10\"", "3405803786"])
    func `anything but four or sixteen bytes does not decode`(json: String) {
        #expect(throws: DecodingError.self) {
            try Coding.decode(InternetAddress.self, fromJSON: json)
        }
    }

    @Test func `an endpoint is an address and a port, and survives coding`() throws {
        let endpoint = Endpoint(address: .ipv4(203, 0, 113, 10), port: 443)
        #expect(endpoint.address == .ipv4(203, 0, 113, 10))
        #expect(endpoint.port == 443)
        #expect(endpoint != Endpoint(address: .ipv4(203, 0, 113, 10), port: 80))
        #expect(try Coding.throughJSON(endpoint) == endpoint)
        #expect(try Coding.throughPropertyList(endpoint) == endpoint)
    }
}
