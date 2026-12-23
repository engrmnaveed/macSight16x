// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// What of a DHCP message is hidden: its authentication, what may hold one and is not read, and what may be a
/// credential in a text. The secrets here are made up, and no expected text holds one.
@Suite("Layers: DHCP secrets")
struct DHCPSecretsTests {
    // MARK: Authentication

    static let password = Array("not-a-password".utf8)

    @Test func `the authentication of a message is hidden`() throws {
        let dhcp = try DHCPOptionTests.layer(hex("350103") + Packet.option(90, Self.password) + [255])
        let field = try #require(dhcp.field(.dhcp(.authentication)))
        #expect(field.value == .hidden)
        #expect(field.range.count == Self.password.count)
        // A second one is a part of it, and hidden too.
        let twice = try DHCPOptionTests.layer(Packet.option(90, Self.password) + Packet.option(90, Self.password))
        #expect(twice.everyPart(.dhcp(.authentication)).map(\.value) == [.hidden, .hidden])
    }

    @Test func `the bytes left are hidden too when they may hold the authentication`() throws {
        let past = try DHCPOptionTests.layer([90, 200] + Self.password)
        #expect(past.condition == .malformed(.optionLength))
        #expect(past.fields.last?.name == .undecoded)
        #expect(past.fields.last?.value == .hidden)

        let many = [[UInt8]](repeating: [12, 1, 0x61], count: LayerLimits.options).flatMap(\.self)
        let unread = try DHCPOptionTests.layer(many + Packet.option(90, Self.password))
        #expect(unread.field(.dhcp(.optionsNotRead))?.value == .hidden)

        let whole = Packet.dhcpPacket(Packet.dhcp(Packet.option(90, Self.password)))
        let cut = decode(Array(whole.dropLast(3)), .ipv4, originalLength: whole.count)
        #expect(cut.layer(.dhcp)?.fields.last?.value == .hidden)
    }

    /// Both name fields have the authentication in them, and only the options after them say so. Until the last of
    /// those options is here, another may.
    @Test func `a name field is hidden while nothing here says whether it is a name`() {
        let field = Packet.option(90, Self.password) + [255]
        let whole = Packet.dhcpPacket(Packet.dhcp(
            hex("350103 34 01 03 0c 01 61 ff"),
            serverName: field,
            bootFile: field
        ))
        for missing in 0 ... whole.count {
            let tree = decode(Array(whole.dropLast(missing)), .ipv4, originalLength: whole.count)
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            // The fields start at bytes 72 and 136, and 14 bytes follow them: four, and then the options.
            let names = tree.layer(.dhcp)?.fields.filter { [72, 136].contains($0.range.lowerBound) } ?? []
            let count = missing < 128 + 14 ? 2 : missing < 192 + 14 ? 1 : 0
            let value = missing == 0 ? LayerFieldValue.group : .hidden
            #expect(names.map(\.value) == [LayerFieldValue](repeating: value, count: count), "\(missing) missing")
        }
    }

    // MARK: Texts

    static func text(_ value: String) -> [String] {
        let tree = decode(Packet.dhcpPacket(Packet.dhcp(Packet.option(67, value) + [255])), .ipv4)
        #expect(tree.summary == "ipv4, udp, dhcp")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        return shown(tree)
    }

    /// The text of every field that shows one, and the length of every text that is hidden.
    static func shown(_ tree: LayerTree) -> [String] {
        tree.everyLeaf.compactMap { leaf in
            if leaf.name == .dhcp(.hiddenText) {
                #expect(leaf.value == .hidden)
                return "hidden \(leaf.range.count)"
            }
            guard case let .text(text) = leaf.value else { return nil }
            return text.untrusted
        }
    }

    static let values: [HTTPAddressTests.Value] = [
        ("image.bin", ["image.bin"]),
        ("http://example.com/a;b=c/image.bin", ["http://example.com/a;b=c/image.bin"]),
        ("a, see admin@example.com", ["a, see admin@example.com"]),
        ("http://example.com/a?b=made-up", ["http://example.com/a", "hidden 10"]),
        ("http://example.com/a#made-up", ["http://example.com/a", "hidden 8"]),
        ("http://made:up@example.com/a", ["http://", "hidden 21"]),
        ("made:up@example.com", ["hidden 19"]),
        ("/a;token=made-up/b", ["/a;token=", "hidden 9"]),
        ("password=made-up", ["password=", "hidden 7"]),
        ("password \r\n=made-up", ["password \r\n=", "hidden 7"]),
        ("password \u{1B}\u{7F}=made-up", ["password \u{1B}\u{7F}=", "hidden 7"]),
        ("/http%3A%2F%2Fmade%3Aup%40example.com", ["/http%3A%2F%2F", "hidden 23"]),
        // No slash that is written as one ends what may be a user name.
        ("http%3A%2F%2Fmade%3Aup%40example.com", ["hidden 36"]),
        ("a?b\0", ["a", "hidden 2"]),
    ]

    @Test(arguments: values)
    func `a text is shown up to what may be a credential`(value: String, fields: [String]) {
        #expect(Self.text(value) == fields)
    }

    /// The options whose value is text, by their codes in RFC 2132.
    static let texts: [UInt8] = [12, 14, 15, 17, 18, 40, 47, 56, 60, 64, 66, 67]

    @Test func `the options tried here are all whose value is text`() {
        let codes = DHCPOptionLayout.all.keys.filter { code in
            guard case .text = DHCPOptionLayout.all[code] else { return false }
            return true
        }
        #expect(codes.sorted() == Self.texts)
    }

    @Test(arguments: HTTPAddressTests.secret)
    func `an address shows no credential, whichever text it is in`(address: String) {
        let messages = Self.texts.map { Packet.dhcp(Packet.option($0, address) + [255]) } + [
            Packet.dhcp([255], serverName: Array(address.utf8)),
            Packet.dhcp([255], bootFile: Array(address.utf8)),
            Packet.dhcp([1, 2, 3, 4], bootFile: Array(address.utf8), cookie: [1, 2, 3, 4]),
            Packet.dhcp(hex("340101 ff"), bootFile: Packet.option(67, address) + [255]),
        ]
        for message in messages {
            let tree = decode(Packet.dhcpPacket(message), .ipv4)
            #expect(tree.summary == "ipv4, udp, dhcp")
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            #expect(!tree.showsText("made-up"))
            #expect(Self.shown(tree).count { $0.hasPrefix("hidden") } == 1)
        }
    }
}
