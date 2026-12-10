// SPDX-License-Identifier: Apache-2.0

import SightNet
import SightPolicy
import Testing

/// A block has one form: host bits zero, a length within its family, IPv4-mapped blocks held as IPv4.
@Suite("Address ranges")
struct AddressRangeTests {
    @Test(arguments: [
        ("0.0.0.0", 0),
        ("10.0.0.0", 8),
        ("192.0.2.0", 24),
        ("192.0.2.6", 31),
        ("192.0.2.7", 32),
        ("::", 0),
        ("2001:db8::", 32),
        ("2001:db8:0:1:8000::", 65),
        ("2001:db8::7", 128),
    ] as [(String, UInt8)])
    func `a prefix with no bits past its length is a block`(_ prefix: String, length: UInt8) throws {
        let range = try AddressRange(prefix: Address.any(prefix), length: length)
        #expect(range.first == Address.any(prefix))
        #expect(range.length == length)
        #expect(range.contains(Address.any(prefix)))
    }

    @Test(arguments: [
        ("10.0.0.1", UInt8(8), ModelRefusal.hostBitsSet),
        ("192.0.2.1", 31, .hostBitsSet),
        ("192.0.2.128", 24, .hostBitsSet),
        ("128.0.0.0", 0, .hostBitsSet),
        ("2001:db8::1", 32, .hostBitsSet),
        ("2001:db8:0:1::1", 64, .hostBitsSet),
        ("2001:db8::1", 127, .hostBitsSet),
        ("192.0.2.0", 33, .prefixLengthTooLong),
        ("2001:db8::", 129, .prefixLengthTooLong),
    ])
    func `anything else is refused`(_ prefix: String, length: UInt8, refusal: ModelRefusal) {
        #expect(throws: refusal) { try AddressRange(prefix: Address.any(prefix), length: length) }
    }

    @Test func `a block inside the IPv4-mapped block is held as IPv4`() throws {
        let mapped = try AddressRange(prefix: Address.v6("::ffff:192.0.2.0"), length: 120)
        #expect(mapped == Address.range("192.0.2.0/24"))
        #expect(mapped.family == .ipv4)
        #expect(try AddressRange(prefix: Address.v6("::ffff:0.0.0.0"), length: 96) == Address.range("0.0.0.0/0"))
    }

    @Test func `nothing else is translated`() throws {
        let nat64 = try AddressRange(prefix: Address.v6("64:ff9b::"), length: 96)
        #expect(nat64.family == .ipv6)
        #expect(!nat64.contains(Address.v4("10.0.0.1")))
        let shortOfMapped = try AddressRange(prefix: Address.v6("::"), length: 80)
        #expect(shortOfMapped.family == .ipv6)
        #expect(!shortOfMapped.contains(Address.v6("::ffff:192.0.2.1")))
    }

    @Test func `an exact block holds one address, IPv4-mapped read as IPv4`() {
        #expect(AddressRange(exactly: Address.v4("192.0.2.7")) == Address.range("192.0.2.7/32"))
        #expect(AddressRange(exactly: Address.v6("::ffff:192.0.2.7")) == Address.range("192.0.2.7/32"))
        #expect(AddressRange(exactly: Address.v6("2001:db8::7")) == Address.range("2001:db8::7/128"))
    }

    @Test func `this Mac is loopback alone as a source, and with the unspecified addresses as a destination`() {
        #expect(AddressRange.thisMacAsSource == [Address.range("127.0.0.0/8"), Address.range("::1/128")])
        #expect(AddressRange.thisMac(.inbound) == AddressRange.thisMacAsSource)
        #expect(AddressRange.thisMac(.outbound) == AddressRange.thisMacAsDestination)
        #expect(ScopeEntry.thisMac(.inbound).allSatisfy { $0.direction == .inbound })
        #expect(ScopeEntry.thisMac(.outbound).allSatisfy { $0.direction == .outbound })
        #expect(AddressRange.thisMacAsDestination == [
            Address.range("127.0.0.0/8"), Address.range("0.0.0.0/32"), Address.range("::1/128"),
            Address.range("::/128"),
        ])
    }

    @Test func `a block codes as its first address and length, and decoding checks it again`() throws {
        let ranges = [Address.range("10.0.0.0/8"), Address.range("2001:db8::/32"), Address.range("::/0")]
        #expect(try Coding.throughJSON(ranges) == ranges)
        #expect(try Coding.throughPropertyList(ranges) == ranges)
        #expect(throws: (any Error).self) {
            try Coding.decode(AddressRange.self, json: #"{"prefix":[10,0,0,1],"length":8}"#)
        }
        #expect(throws: (any Error).self) {
            try Coding.decode(AddressRange.self, json: #"{"prefix":[10,0,0,0],"length":33}"#)
        }
        #expect(throws: (any Error).self) {
            try Coding.decode(AddressRange.self, json: #"{"prefix":[10,0,0],"length":8}"#)
        }
    }
}
