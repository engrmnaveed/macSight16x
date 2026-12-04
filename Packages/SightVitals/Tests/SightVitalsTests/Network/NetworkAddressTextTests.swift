// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// Addresses come from the ranges kept for documentation: 192.0.2.0/24 and 2001:db8::/32.
struct NetworkAddressTextTests {
    @Test func `an IPv4 address is written in dotted form`() {
        #expect(NetworkAddressText.ipv4([192, 0, 2, 10]) == "192.0.2.10")
        #expect(NetworkAddressText.ipv4([127, 0, 0, 1]) == "127.0.0.1")
    }

    @Test(arguments: [[], [192, 0, 2], [192, 0, 2, 10, 1]] as [[UInt8]])
    func `an IPv4 address of the wrong length has no text`(bytes: [UInt8]) {
        #expect(NetworkAddressText.ipv4(bytes) == nil)
    }

    @Test func `an IPv6 address is written in its shortest form`() {
        let documentation: [UInt8] = [0x20, 0x01, 0x0D, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x10]
        #expect(NetworkAddressText.ipv6(documentation) == "2001:db8::10")
        #expect(NetworkAddressText.ipv6([UInt8](repeating: 0, count: 15) + [1]) == "::1")
    }

    @Test func `a link-local address loses an interface index put into it`() {
        let embedded: [UInt8] = [0xFE, 0x80, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
        #expect(NetworkAddressText.ipv6(embedded) == "fe80::1")
        let clean: [UInt8] = [0xFE, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
        #expect(NetworkAddressText.ipv6(clean) == "fe80::1")
    }

    @Test func `other addresses keep every byte`() {
        let documentation: [UInt8] = [0x20, 0x01, 0x0D, 0xB8, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]
        #expect(NetworkAddressText.ipv6(documentation) == "2001:db8:4::1")
    }

    @Test(arguments: [[], [UInt8](repeating: 0, count: 4), [UInt8](repeating: 0, count: 17)] as [[UInt8]])
    func `an IPv6 address of the wrong length has no text`(bytes: [UInt8]) {
        #expect(NetworkAddressText.ipv6(bytes) == nil)
    }
}
