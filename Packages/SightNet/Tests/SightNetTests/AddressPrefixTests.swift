// SPDX-License-Identifier: Apache-2.0

import SightNet
import Testing

/// Address text as a person writes it: what is read, what it reads as, how it is written back, and what is refused.
struct AddressPrefixTests {
    /// Text that is an address, the bytes and prefix length it reads as, and the text it is written back as.
    struct Accepted: CustomTestStringConvertible, Sendable {
        let text: String
        let octets: [UInt8]
        let length: UInt8
        let written: String

        init(_ text: String, _ octets: [UInt8], _ length: UInt8, _ written: String) {
            self.text = text
            self.octets = octets
            self.length = length
            self.written = written
        }

        var testDescription: String {
            text
        }
    }

    static let zeros16 = [UInt8](repeating: 0, count: 16)
    static let documentation: [UInt8] = [0x20, 0x01, 0x0D, 0xB8] + [UInt8](repeating: 0, count: 12)

    static func v6(_ groups: [UInt16]) -> [UInt8] {
        groups.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
    }

    static let accepted: [Accepted] = [
        Accepted("203.0.113.7", [203, 0, 113, 7], 32, "203.0.113.7"),
        Accepted("0.0.0.0", [0, 0, 0, 0], 32, "0.0.0.0"),
        Accepted("255.255.255.255", [255, 255, 255, 255], 32, "255.255.255.255"),
        Accepted("203.0.113.0/24", [203, 0, 113, 0], 24, "203.0.113.0/24"),
        Accepted("0.0.0.0/0", [0, 0, 0, 0], 0, "0.0.0.0/0"),
        Accepted("203.0.113.7/32", [203, 0, 113, 7], 32, "203.0.113.7"),
        Accepted("198.51.100.128/25", [198, 51, 100, 128], 25, "198.51.100.128/25"),
        Accepted("::", zeros16, 128, "::"),
        Accepted("::1", v6([0, 0, 0, 0, 0, 0, 0, 1]), 128, "::1"),
        Accepted("2001:db8::1", v6([0x2001, 0xDB8, 0, 0, 0, 0, 0, 1]), 128, "2001:db8::1"),
        Accepted("2001:DB8::1", v6([0x2001, 0xDB8, 0, 0, 0, 0, 0, 1]), 128, "2001:db8::1"),
        Accepted("2001:0db8:0000:0000:0000:0000:0000:0001", v6([0x2001, 0xDB8, 0, 0, 0, 0, 0, 1]), 128, "2001:db8::1"),
        Accepted("2001:db8:0:0:1:0:0:1", v6([0x2001, 0xDB8, 0, 0, 1, 0, 0, 1]), 128, "2001:db8::1:0:0:1"),
        Accepted("2001:db8:0:1:1:1:1:1", v6([0x2001, 0xDB8, 0, 1, 1, 1, 1, 1]), 128, "2001:db8:0:1:1:1:1:1"),
        Accepted("2001:db8::1:1:1:1:1", v6([0x2001, 0xDB8, 0, 1, 1, 1, 1, 1]), 128, "2001:db8:0:1:1:1:1:1"),
        Accepted("1:2:3:4:5:6:7::", v6([1, 2, 3, 4, 5, 6, 7, 0]), 128, "1:2:3:4:5:6:7:0"),
        Accepted("::2:3:4:5:6:7:8", v6([0, 2, 3, 4, 5, 6, 7, 8]), 128, "0:2:3:4:5:6:7:8"),
        Accepted("0:0:0:0:0:0:0:0", zeros16, 128, "::"),
        Accepted("1:0:0:2:0:0:0:3", v6([1, 0, 0, 2, 0, 0, 0, 3]), 128, "1:0:0:2::3"),
        Accepted("1:0:0:0:2:0:0:0", v6([1, 0, 0, 0, 2, 0, 0, 0]), 128, "1::2:0:0:0"),
        Accepted("0:0:1:0:0:0:0:0", v6([0, 0, 1, 0, 0, 0, 0, 0]), 128, "0:0:1::"),
        Accepted("FFFF::", v6([0xFFFF, 0, 0, 0, 0, 0, 0, 0]), 128, "ffff::"),
        Accepted("::ffff:203.0.113.7", v6([0, 0, 0, 0, 0, 0xFFFF, 0xCB00, 0x7107]), 128, "::ffff:203.0.113.7"),
        Accepted("::ffff:cb00:7107", v6([0, 0, 0, 0, 0, 0xFFFF, 0xCB00, 0x7107]), 128, "::ffff:203.0.113.7"),
        Accepted("::ffff:0:0", v6([0, 0, 0, 0, 0, 0xFFFF, 0, 0]), 128, "::ffff:0.0.0.0"),
        Accepted("::ffff:0.0.0.0/96", v6([0, 0, 0, 0, 0, 0xFFFF, 0, 0]), 96, "::ffff:0.0.0.0/96"),
        Accepted("::203.0.113.7", v6([0, 0, 0, 0, 0, 0, 0xCB00, 0x7107]), 128, "::cb00:7107"),
        Accepted("64:ff9b::203.0.113.7", v6([0x64, 0xFF9B, 0, 0, 0, 0, 0xCB00, 0x7107]), 128, "64:ff9b::cb00:7107"),
        Accepted("1:2:3:4:5:6:1.2.3.4", v6([1, 2, 3, 4, 5, 6, 0x102, 0x304]), 128, "1:2:3:4:5:6:102:304"),
        Accepted("2001:db8::/32", documentation, 32, "2001:db8::/32"),
        Accepted("::/0", zeros16, 0, "::/0"),
        Accepted("fe80::/10", v6([0xFE80, 0, 0, 0, 0, 0, 0, 0]), 10, "fe80::/10"),
        Accepted("2001:db8::1/128", v6([0x2001, 0xDB8, 0, 0, 0, 0, 0, 1]), 128, "2001:db8::1"),
        Accepted(
            "ffff:ffff:ffff:ffff:ffff:ffff:255.255.255.255/128",
            ones16,
            128,
            "ffff:ffff:ffff:ffff:ffff:ffff:ffff:ffff"
        ),
    ]

    static let ones16 = [UInt8](repeating: 255, count: 16)

    @Test(arguments: accepted)
    func `address text reads as its bytes and prefix length, and is written back in one form`(_ row: Accepted) throws {
        let prefix = try AddressPrefix(text: row.text)
        #expect(prefix.address.octets == row.octets)
        #expect(prefix.length == row.length)
        #expect(prefix.text == row.written)
        #expect(try AddressPrefix(text: prefix.text) == prefix)
    }

    /// Text that is not an address, and the first rule it breaks.
    static let refused: [(String, AddressTextRefusal)] = [
        ("", .empty),
        (String(repeating: "1", count: 65), .tooLong),
        ("1:2:3:4:5:6:7:8:1:2:3:4:5:6:7:8:1:2:3:4:5:6:7:8:1:2:3:4:5:6:7:8/128", .tooLong),
        ("203.0.113.7:443", .port),
        ("203.0.113.7:", .notAnAddress),
        ("203.0.113.7:x", .notAnAddress),
        ("203.0.113.7:4a", .notAnAddress),
        ("[2001:db8::1]", .brackets),
        ("[2001:db8::1]:443", .brackets),
        ("2001:db8::1]", .brackets),
        ("fe80::1%en0", .zone),
        ("::ffff:203.0.113.7%en0", .zone),
        ("203.0.113.07", .leadingZero),
        ("010.0.0.1", .leadingZero),
        ("00.0.0.1", .leadingZero),
        ("::ffff:1.2.3.04", .leadingZero),
        ("203.0.113.256", .partOutOfRange),
        ("1234.0.0.1", .partOutOfRange),
        ("::ffff:1.2.3.256", .partOutOfRange),
        ("12345::", .partOutOfRange),
        ("1:2:3:4:5:6:7:00000", .partOutOfRange),
        ("203.0.113", .notAnAddress),
        ("203.0.113.7.1", .notAnAddress),
        ("203.0.113.", .notAnAddress),
        (".203.0.113.7", .notAnAddress),
        ("203..113.7", .notAnAddress),
        ("0x7f.0.0.1", .notAnAddress),
        ("127.1", .notAnAddress),
        ("2130706433", .notAnAddress),
        (" 203.0.113.7", .notAnAddress),
        ("203.0.113.7 ", .notAnAddress),
        ("+1.2.3.4", .notAnAddress),
        ("-1.2.3.4", .notAnAddress),
        ("\u{0661}.\u{0662}.\u{0663}.\u{0664}", .notAnAddress),
        ("\u{FF12}\u{FF10}\u{FF13}.0.113.7", .notAnAddress),
        ("203\u{FF0E}0.113.7", .notAnAddress),
        ("1.2.3.4\u{0}", .notAnAddress),
        ("1::2::3", .notAnAddress),
        (":::1", .notAnAddress),
        ("1:::2", .notAnAddress),
        ("1:2:3:4:5:6:7:8:9", .notAnAddress),
        ("1:2:3:4:5:6:7", .notAnAddress),
        ("1:2:3:4:5:6:7:8::", .notAnAddress),
        ("::1:2:3:4:5:6:7:8", .notAnAddress),
        ("1:2:3:4::5:6:7:8", .notAnAddress),
        ("g::", .notAnAddress),
        (":1::", .notAnAddress),
        ("1::2:", .notAnAddress),
        ("1:", .notAnAddress),
        (":", .notAnAddress),
        (":1", .notAnAddress),
        ("1.2.3.4::", .notAnAddress),
        ("::1.2.3.4:5", .notAnAddress),
        ("1:2:3:4:5:6:7:1.2.3.4", .notAnAddress),
        ("1:2:3:4:5:6:7:8:1.2.3.4", .notAnAddress),
        ("::1.2.3", .notAnAddress),
        ("203.0.113.7/", .notAnAddress),
        ("/24", .notAnAddress),
        ("203.0.113.0/+24", .notAnAddress),
        ("203.0.113.0/24/24", .notAnAddress),
        ("203.0.113.0/2a", .notAnAddress),
        ("203.0.113.0/ 24", .notAnAddress),
        ("203.0.113.0/024", .leadingZero),
        ("203.0.113.0/00", .leadingZero),
        ("203.0.113.7/33", .lengthOutOfRange),
        ("203.0.113.0/1000", .lengthOutOfRange),
        ("2001:db8::/129", .lengthOutOfRange),
        ("203.0.113.7/24", .bitsPastPrefix(try! AddressPrefix(text: "203.0.113.0/24"))),
        ("2001:db8::1/64", .bitsPastPrefix(try! AddressPrefix(text: "2001:db8::/64"))),
        ("0.0.0.1/0", .bitsPastPrefix(try! AddressPrefix(text: "0.0.0.0/0"))),
        ("::ffff:203.0.113.7/120", .bitsPastPrefix(try! AddressPrefix(text: "::ffff:203.0.113.0/120"))),
    ]

    @Test(arguments: refused)
    func `text that is not an address is refused with the first rule it breaks`(
        _ text: String,
        _ refusal: AddressTextRefusal
    ) {
        #expect(throws: refusal) { try AddressPrefix(text: text) }
    }

    @Test func `the longest address text there is fits the length bound`() throws {
        let longest = "0000:0000:0000:0000:0000:0000:255.255.255.255/128"
        #expect(longest.utf8.count <= AddressPrefix.maximumTextBytes)
        #expect(try AddressPrefix(text: longest).length == 128)
    }

    @Test func `a prefix is made from an address and a length only when no bit past the length is set`() {
        let network = InternetAddress.ipv4(203, 0, 113, 0)
        #expect(AddressPrefix(address: network, length: 24)?.text == "203.0.113.0/24")
        #expect(AddressPrefix(address: network, length: 32)?.text == "203.0.113.0")
        #expect(AddressPrefix(address: .ipv4(203, 0, 113, 7), length: 24) == nil)
        #expect(AddressPrefix(address: network, length: 33) == nil)
        #expect(AddressPrefix(address: .ipv6(high: 0x2001_0DB8_0000_0000, low: 0), length: 32)?.text == "2001:db8::/32")
        #expect(AddressPrefix(address: .ipv6(high: 0, low: 1), length: 129) == nil)
        #expect(AddressPrefix(address: .ipv6(high: 0, low: 1), length: 0) == nil)
        #expect(AddressPrefix(address: .ipv6(high: 0, low: 0), length: 0)?.text == "::/0")
    }

    @Test func `whether an address has a prefix can be asked from outside the package`() {
        let address = InternetAddress.ipv4(203, 0, 113, 7)
        #expect(address.hasPrefix(.ipv4(203, 0, 113, 0), length: 24))
        #expect(!address.hasPrefix(.ipv4(203, 0, 112, 0), length: 24))
        #expect(address.hasPrefix(.ipv4(0, 0, 0, 0), length: 0))
        #expect(!address.hasPrefix(.ipv6(high: 0, low: 0), length: 0))
    }
}
