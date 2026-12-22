// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import SightNet
import Testing

/// The options of a DHCP message: the layout of each, those in the name fields, values in several parts, and the one
/// that is hidden.
@Suite("Layers: DHCP options")
struct DHCPOptionTests {
    /// The layer of a message with these options.
    static func layer(_ options: [UInt8]) throws -> Layer {
        let tree = decode(Packet.dhcpPacket(Packet.dhcp(options)), .ipv4)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        return try #require(tree.layer(.dhcp))
    }

    /// What an option's value looks like in the outline, without where it is.
    static func values(_ code: UInt8, _ value: [UInt8]) throws -> [String] {
        let tree = decode(Packet.dhcpPacket(Packet.dhcp(Packet.option(code, value))), .ipv4)
        let lines = tree.outline(.dhcp).split(separator: "\n").drop { !$0.contains("- optionLength") }.dropFirst()
        return lines.map { line in
            String(line.trimmingPrefix(#/ +- /#).replacing(#/ [0-9]+\.\.<[0-9]+/#, with: ""))
        }
    }

    // MARK: Layouts

    /// How long the value of each option may be, as RFC 2132 says it: a size every value is a multiple of, the
    /// smallest length, and the greatest.
    struct Lengths: CustomTestStringConvertible {
        var codes: [UInt8]
        var size: Int
        var least: Int
        var most = 255

        var testDescription: String {
            "options \(codes)"
        }

        func takes(_ length: Int) -> Bool {
            length % size == 0 && length >= least && length <= most
        }
    }

    static let lengths = [
        // "its length is 4".
        Lengths(codes: [1, 2, 16, 24, 28, 32, 35, 38, 50, 51, 54, 58, 59], size: 4, least: 4, most: 4),
        // "The minimum length … is 4 octets, and the length MUST always be a multiple of 4."
        Lengths(codes: [3, 4, 5, 6, 7, 8, 9, 10, 11, 41, 42, 44, 45, 48, 49, 65], size: 4, least: 4),
        Lengths(codes: [69, 70, 71, 72, 73, 74, 75, 76], size: 4, least: 4),
        // "Its minimum length is 0 (indicating no home agents are available)".
        Lengths(codes: [68], size: 4, least: 0),
        // "The minimum length of this option is 8, and the length MUST be a multiple of 8."
        Lengths(codes: [21, 33], size: 8, least: 8),
        // "Its minimum length is 1."
        Lengths(codes: [12, 14, 15, 17, 18, 40, 43, 47, 55, 56, 60, 64, 66, 67], size: 1, least: 1),
        // "its length is 1".
        Lengths(codes: [19, 20, 23, 27, 29, 30, 31, 34, 36, 37, 39, 46, 52, 53], size: 1, least: 1, most: 1),
        // "its length is 2".
        Lengths(codes: [13, 22, 26, 57], size: 2, least: 2, most: 2),
        // "Its minimum length is 2, and the length MUST be a multiple of 2."
        Lengths(codes: [25], size: 2, least: 2),
        // "its minimum length is 2".
        Lengths(codes: [61], size: 1, least: 2),
        // Those with no layout here.
        Lengths(codes: [62, 63] + Array(77 ... 254), size: 1, least: 0),
    ]

    @Test func `the lengths are given for every option but the two that have none`() {
        #expect(Self.lengths.flatMap(\.codes).sorted() == Array(1 ... 254))
    }

    @Test(arguments: lengths)
    func `an option takes the lengths its RFC gives it, and no other`(_ lengths: Lengths) throws {
        for code in lengths.codes {
            for length in 0 ... 17 {
                let dhcp = try Self.layer(Packet.option(code, [UInt8](repeating: 1, count: length)))
                let expected = lengths.takes(length) ? LayerCondition.decoded : .malformed(.optionLength)
                #expect(dhcp.condition == expected, "option \(code) of \(length) bytes")
            }
        }
    }

    static let address: [UInt8] = [192, 0, 2, 7]

    /// A value, and what it is read as in each of some options.
    struct Value: CustomTestStringConvertible {
        var codes: [UInt8]
        var bytes: [UInt8]
        var fields: [String]

        init(_ codes: [UInt8], _ bytes: [UInt8], _ fields: String...) {
            self.codes = codes
            self.bytes = bytes
            self.fields = fields
        }

        init(_ codes: [UInt8], _ text: String, _ fields: String...) {
            self.codes = codes
            bytes = Array(text.utf8)
            self.fields = fields
        }

        var testDescription: String {
            "options \(codes): \(fields)"
        }
    }

    static let read = [
        // Those with a name of their own.
        Value([1], [255, 255, 255, 0], "subnetMask = 255.255.255.0"),
        Value([2], hex("ffffb9b0"), "timeOffset = 4294949296"),
        Value([3], address + [192, 0, 2, 8], "router = 192.0.2.7", "router = 192.0.2.8"),
        Value([6], address, "nameServer = 192.0.2.7"),
        Value([12], "studio", "hostName = \"studio\""),
        Value([15], "example.com", "domainName = \"example.com\""),
        Value([26], hex("05dc"), "interfaceMTU = 1500"),
        Value([28], [192, 0, 2, 255], "broadcastAddress = 192.0.2.255"),
        Value([42], address, "timeServer = 192.0.2.7"),
        Value([43], [1, 2, 3], "vendorInformation = bytes"),
        Value([50], address, "requestedAddress = 192.0.2.7"),
        Value([51], hex("00000e10"), "leaseTime = 3600"),
        Value([52], [0], "overload = 0"),
        Value([53], [8], "messageType = 8"),
        Value([54], address, "serverIdentifier = 192.0.2.7"),
        Value([55], [1, 121], "requestedOption = 1", "requestedOption = 121"),
        Value([56], "no address left", "message = \"no address left\""),
        Value([57], hex("0240"), "maximumMessageSize = 576"),
        Value([58], hex("00000708"), "renewalTime = 1800"),
        Value([59], hex("00000c4e"), "rebindingTime = 3150"),
        Value([60], "example", "vendorClass = \"example\""),
        Value([61], [1] + Packet.here, "clientIdentifierType = 1", "clientIdentifier = 00:00:5e:00:53:01"),
        Value([61], [1, 2, 3], "clientIdentifierType = 1", "clientIdentifier = bytes"),
        Value([61], [0] + Packet.here, "clientIdentifierType = 0", "clientIdentifier = bytes"),
        Value([66], "boot.example.com", "bootServerName = \"boot.example.com\""),
        Value([67], "image.bin", "bootFileName = \"image.bin\""),
        // Those that go by their kind.
        Value([16, 32], address, "optionAddress = 192.0.2.7"),
        Value(
            [4, 5, 7, 8, 9, 10, 11, 21, 33, 41, 44, 45, 48, 49, 65, 68] + Array(69 ... 76),
            address + [198, 51, 100, 1],
            "optionAddress = 192.0.2.7", "optionAddress = 198.51.100.1"
        ),
        Value([14, 17, 18, 40, 47, 64], "a/b", "optionText = \"a/b\""),
        Value([19, 20, 23, 27, 29, 30, 31, 34, 36, 37, 39, 46], [1], "optionNumber = 1"),
        Value([13, 22, 25], hex("0244"), "optionNumber = 580"),
        Value([25], hex("0044 05dc"), "optionNumber = 68", "optionNumber = 1500"),
        Value([24, 35, 38], hex("00000258"), "optionNumber = 600"),
        // Those with no layout here.
        Value([62, 63, 77, 81, 119, 121, 254], [1, 2], "optionData = bytes"),
    ]

    @Test(arguments: read)
    func `an option's value is read as what it is`(_ value: Value) throws {
        for code in value.codes {
            #expect(try Self.values(code, value.bytes) == value.fields, "option \(code)")
        }
    }

    @Test func `every option with a layout has its value read by a test`() {
        #expect(Set(Self.read.flatMap(\.codes)).isSuperset(of: DHCPOptionLayout.all.keys.filter { $0 != 90 }))
    }

    @Test func `the zeros that end a text are not part of it`() throws {
        #expect(try Self.values(12, hex("61 62 00")) == ["hostName = \"ab\"", "textPadding = bytes"])
        #expect(try Self.values(12, hex("61 00 62 00 00")) == ["hostName = \"a\0b\"", "textPadding = bytes"])
        #expect(try Self.values(12, hex("00 00")) == ["textPadding = bytes"])
    }

    // MARK: Options in the name fields

    static let inNames = hex("0c 01 61 ff 00 00")

    /// What the two fields are for each value of the overload option.
    @Test(arguments: zip([0, 1, 2, 3, 4] as [UInt8], [
        ["serverName", "textPadding", "bootFile", "textPadding"],
        ["serverName", "textPadding", "bootFileOptions"],
        ["serverNameOptions", "bootFile", "textPadding"],
        ["serverNameOptions", "bootFileOptions"],
        ["serverName", "textPadding", "bootFile", "textPadding"],
    ]))
    func `the name fields hold options when the message says so`(overload: UInt8, names: [String]) throws {
        let groups = (overload == 2 || overload == 3 ? [72 ..< 136] : [])
            + (overload == 1 || overload == 3 ? [136 ..< 264] : [])
        let message = Packet.dhcp([52, 1, overload, 255], serverName: Self.inNames, bootFile: Self.inNames)
        let tree = decode(Packet.dhcpPacket(message), .ipv4)
        #expect(tree.summary == "ipv4, udp, dhcp")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        let dhcp = try #require(tree.layer(.dhcp))
        let found = dhcp.fields.filter { $0.range.lowerBound >= 72 && $0.range.upperBound <= 264 }
        #expect(found.map(\.name.parts.name) == names)
        #expect(found.filter { $0.value == .group }.map(\.range) == groups)
        #expect(dhcp.everyPart(.dhcp(.hostName)).count == groups.count % 2)
        #expect(dhcp.everyPart(.dhcp(.optionData)).count == (groups.count == 2 ? 2 : 0))
    }

    @Test func `an option in a name field ends in that field`() {
        // 62 bytes and the two before them fill the field of 64; one more is past its end.
        for (length, summary) in [(62, "ipv4, udp, dhcp"), (63, "ipv4, udp, dhcp (malformed optionLength)")] {
            let name = [12, UInt8(length)] + [UInt8](repeating: 0x61, count: 62)
            let message = Packet.dhcp(hex("34 01 02 ff"), serverName: name)
            let tree = decode(Packet.dhcpPacket(message), .ipv4)
            #expect(tree.summary == summary)
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }

    @Test func `an overload that is not one value is not followed`() throws {
        for options in ["34 01 01 34 01 01 ff", "ff 34 01 01"] {
            let message = Packet.dhcp(hex(options), bootFile: Self.inNames)
            let dhcp = try #require(decode(Packet.dhcpPacket(message), .ipv4).layer(.dhcp))
            #expect(dhcp.field(.dhcp(.bootFileOptions)) == nil)
            #expect(dhcp.field(.dhcp(.bootFile)) != nil)
        }
    }

    /// A pad has no length after it, so the byte that follows is the next option's code.
    @Test func `a pad before the overload does not hide it`() throws {
        let message = Packet.dhcp(hex("00 34 01 01 ff"), bootFile: Self.inNames)
        let dhcp = try #require(decode(Packet.dhcpPacket(message), .ipv4).layer(.dhcp))
        #expect(dhcp.field(.dhcp(.bootFileOptions)) != nil)
    }

    @Test func `the name fields are bytes when the capture ends before the message says what they are`() {
        let whole = Packet.dhcpPacket(Packet.dhcp(hex("350101 34 01 03 ff 00"), serverName: Self.inNames))
        // The End option is the last byte that matters; the one after it only fills the message.
        for (missing, fields) in [(1, ["serverNameOptions", "bootFileOptions"]), (2, ["serverName", "bootFile"])] {
            let tree = decode(Array(whole.dropLast(missing)), .ipv4, originalLength: whole.count)
            #expect(tree.summary == "ipv4, udp, dhcp (cut short)")
            let names = tree.layer(.dhcp)?.fields.filter { $0.range.lowerBound >= 72 && $0.range.upperBound <= 264 }
            #expect(names?.map(\.name.parts.name) == fields)
            #expect(names?.map(\.value) == [missing == 1 ? .group : .bytes, missing == 1 ? .group : .bytes])
        }
    }

    // MARK: Values in several parts

    @Test func `the parts of a value are bytes, whatever their lengths`() throws {
        // Three name servers in parts of 5 and 7 bytes, and then of 4 and 8, which would pass for whole ones.
        let servers = Self.address + [198, 51, 100, 1] + [203, 0, 113, 1]
        for first in [5, 4] {
            let options = Packet.option(6, Array(servers.prefix(first))) + Packet.option(53, [5])
                + Packet.option(6, Array(servers.dropFirst(first))) + [255]
            let dhcp = try Self.layer(options)
            #expect(dhcp.condition == .decoded)
            #expect(dhcp.everyPart(.dhcp(.optionData)).map(\.range.count) == [first, 12 - first])
            #expect(dhcp.field(.dhcp(.nameServer)) == nil)
            #expect(dhcp.field(.dhcp(.messageType))?.value == .number(5))
        }
    }

    @Test func `the parts of a value may be in the options and in a name field`() throws {
        let message = Packet.dhcp(
            hex("34 01 01 0c 02 61 62 ff"),
            bootFile: Packet.option(12, "cd") + [255]
        )
        let dhcp = try #require(decode(Packet.dhcpPacket(message), .ipv4).layer(.dhcp))
        #expect(dhcp.everyPart(.dhcp(.optionData)).map(\.range) == [138 ..< 140, 273 ..< 275])
    }

    @Test func `an option of a wrong length is not called wrong when its other part may be missing`() {
        let whole = Packet.dhcpPacket(Packet.dhcp(hex("06 03 c00002 06 01 07 ff")))
        #expect(decode(whole, .ipv4).summary == "ipv4, udp, dhcp")
        let cut = decode(Array(whole.dropLast(4)), .ipv4, originalLength: whole.count)
        #expect(cut.summary == "ipv4, udp, dhcp (cut short)")
        #expect(cut.layer(.dhcp)?.field(.dhcp(.optionData))?.range.count == 3)
    }

    // MARK: The hidden one

    /// The value is made up. It is in no expected text, as no such value is in a tree.
    static let password = Array("not-a-password".utf8)

    @Test func `the authentication of a message is hidden`() throws {
        let dhcp = try Self.layer(hex("350103") + Packet.option(90, Self.password) + [255])
        let field = try #require(dhcp.field(.dhcp(.authentication)))
        #expect(field.value == .hidden)
        #expect(field.range.count == Self.password.count)
        // A second one is a part of it, and hidden too.
        let twice = try Self.layer(Packet.option(90, Self.password) + Packet.option(90, Self.password))
        #expect(twice.everyPart(.dhcp(.authentication)).map(\.value) == [.hidden, .hidden])
    }

    @Test func `the bytes left are hidden too when they may hold the authentication`() throws {
        let past = try Self.layer([90, 200] + Self.password)
        #expect(past.condition == .malformed(.optionLength))
        #expect(past.fields.last?.name == .undecoded)
        #expect(past.fields.last?.value == .hidden)

        let many = [[UInt8]](repeating: [12, 1, 0x61], count: LayerLimits.options).flatMap(\.self)
        let unread = try Self.layer(many + Packet.option(90, Self.password))
        #expect(unread.field(.dhcp(.optionsNotRead))?.value == .hidden)

        let whole = Packet.dhcpPacket(Packet.dhcp(Packet.option(90, Self.password)))
        let cut = decode(Array(whole.dropLast(3)), .ipv4, originalLength: whole.count)
        #expect(cut.layer(.dhcp)?.fields.last?.value == .hidden)
    }
}
