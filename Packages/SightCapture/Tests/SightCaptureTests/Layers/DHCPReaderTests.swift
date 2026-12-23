// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// DHCP messages: their fixed fields, their names, and what makes one malformed.
@Suite("Layers: DHCP")
struct DHCPReaderTests {
    typealias Case = PacketCase

    static let discover = Packet.dhcp(
        hex("350101 3d0701") + Packet.here + Packet.option(12, "studio") + Packet.option(60, "example 1.0")
            + hex("39 02 05dc 37 04 01 03 06 0f")
    )

    @Test func `a client's question decodes to its whole tree`() {
        #expect(decode(Packet.dhcpPacket(Self.discover), .ipv4).outline(.dhcp) == """
        dhcp 28..<311
          - operation 28..<29 = 1
          - hardwareType 29..<30 = 1
          - hardwareLength 30..<31 = 6 bytes (6)
          - hops 31..<32 = 3
          - transaction 32..<36 = 956560166
          - seconds 36..<38 = 4
          - isBroadcast 38..<39 bits 0..<1 = yes
          - reserved 38..<40 bits 1..<16 = 0
          - clientAddress 40..<44 = 192.0.2.40
          - yourAddress 44..<48 = 192.0.2.50
          - nextServer 48..<52 = 192.0.2.2
          - relayAgent 52..<56 = 192.0.2.1
          - clientHardware 56..<62 = 00:00:5e:00:53:01
          - hardwarePadding 62..<72 = bytes
          - textPadding 72..<136 = bytes
          - textPadding 136..<264 = bytes
          - cookie 264..<268 = 1669485411
          - options 268..<311
            - option 268..<271
              - optionCode 268..<269 = 53
              - optionLength 269..<270 = 1 bytes (1)
              - messageType 270..<271 = 1
            - option 271..<280
              - optionCode 271..<272 = 61
              - optionLength 272..<273 = 7 bytes (7)
              - clientIdentifierType 273..<274 = 1
              - clientIdentifier 274..<280 = 00:00:5e:00:53:01
            - option 280..<288
              - optionCode 280..<281 = 12
              - optionLength 281..<282 = 6 bytes (6)
              - hostName 282..<288 = "studio"
            - option 288..<301
              - optionCode 288..<289 = 60
              - optionLength 289..<290 = 11 bytes (11)
              - vendorClass 290..<301 = "example 1.0"
            - option 301..<305
              - optionCode 301..<302 = 57
              - optionLength 302..<303 = 2 bytes (2)
              - maximumMessageSize 303..<305 = 1500
            - option 305..<311
              - optionCode 305..<306 = 55
              - optionLength 306..<307 = 4 bytes (4)
              - requestedOption 307..<308 = 1
              - requestedOption 308..<309 = 3
              - requestedOption 309..<310 = 6
              - requestedOption 310..<311 = 15
        """)
    }

    static let offer = Packet.dhcp(
        hex("350102 0104 ffffff00 0304 c0000201 0608 c0000235 c6336435 0000 3304 00015180 3604 c0000202")
            + Packet.option(15, "example.com") + hex("ff 0000"),
        operation: 2,
        flags: 1,
        serverName: Array("boot.example.com".utf8),
        bootFile: Array("image.bin".utf8)
    )

    @Test func `a server's answer gives its names, its options and what fills the rest`() {
        let lines = decode(Packet.dhcpPacket(Self.offer, to: 68), .ipv4).outline(.dhcp).split(separator: "\n")
        #expect(lines.prefix(9).joined(separator: "\n") == """
        dhcp 28..<323
          - operation 28..<29 = 2
          - hardwareType 29..<30 = 1
          - hardwareLength 30..<31 = 6 bytes (6)
          - hops 31..<32 = 3
          - transaction 32..<36 = 956560166
          - seconds 36..<38 = 4
          - isBroadcast 38..<39 bits 0..<1 = no
          - reserved 38..<40 bits 1..<16 = 1
        """)
        #expect(lines.drop { !$0.contains("- serverName") }.joined(separator: "\n") == Self.offerNamesAndOptions)
    }

    static let offerNamesAndOptions = """
      - serverName 72..<88 = "boot.example.com"
      - textPadding 88..<136 = bytes
      - bootFile 136..<145 = "image.bin"
      - textPadding 145..<264 = bytes
      - cookie 264..<268 = 1669485411
      - options 268..<323
        - option 268..<271
          - optionCode 268..<269 = 53
          - optionLength 269..<270 = 1 bytes (1)
          - messageType 270..<271 = 2
        - option 271..<277
          - optionCode 271..<272 = 1
          - optionLength 272..<273 = 4 bytes (4)
          - subnetMask 273..<277 = 255.255.255.0
        - option 277..<283
          - optionCode 277..<278 = 3
          - optionLength 278..<279 = 4 bytes (4)
          - router 279..<283 = 192.0.2.1
        - option 283..<293
          - optionCode 283..<284 = 6
          - optionLength 284..<285 = 8 bytes (8)
          - nameServer 285..<289 = 192.0.2.53
          - nameServer 289..<293 = 198.51.100.53
        - option 293..<295
          - optionCode 293..<294 = 0
          - optionPadding 294..<295 = bytes
        - option 295..<301
          - optionCode 295..<296 = 51
          - optionLength 296..<297 = 4 bytes (4)
          - leaseTime 297..<301 = 86400
        - option 301..<307
          - optionCode 301..<302 = 54
          - optionLength 302..<303 = 4 bytes (4)
          - serverIdentifier 303..<307 = 192.0.2.2
        - option 307..<320
          - optionCode 307..<308 = 15
          - optionLength 308..<309 = 11 bytes (11)
          - domainName 309..<320 = "example.com"
        - option 320..<321
          - optionCode 320..<321 = 255
        - optionPadding 321..<323 = bytes
    """

    /// Whole messages, for the tests that cut packets short.
    static let messages: [Case] = [
        ("a DHCP question", discover),
        ("a DHCP answer", offer),
        ("options in both name fields, and a name in two parts", Packet.dhcp(
            hex("340103 0c026162 ff"),
            serverName: hex("0c016a ff"),
            bootFile: hex("3604 c0000202")
        )),
        ("a DHCP message with its authentication", Packet.dhcp(hex("350103") + Packet.option(90, "made up") + [255])),
        ("a BOOTP message", Packet.dhcp([1, 2, 3, 4], cookie: [1, 2, 3, 4])),
    ].map { Case($0, Packet.dhcpPacket($1), "ipv4, udp, dhcp") }

    // MARK: Which datagrams

    @Test(arguments: [
        (66, "ipv4, udp, data (noDecoder)"), (67, "ipv4, udp, dhcp"), (68, "ipv4, udp, dhcp"),
        (69, "ipv4, udp, data (noDecoder)"), (547, "ipv4, udp, data (noDecoder)"),
    ])
    func `a datagram's destination port says that it is DHCP`(port: Int, summary: String) {
        #expect(decode(Packet.dhcpPacket(Self.discover, to: port), .ipv4).summary == summary)
    }

    @Test func `a datagram from a server's port to another is not DHCP, and an empty one carries nothing`() {
        var datagram = Packet.udp(Self.discover)
        datagram.replaceSubrange(0 ..< 2, with: Packet.u16(67))
        #expect(decode(Packet.ipv4(17, datagram), .ipv4).summary == "ipv4, udp, data (noDecoder)")
        #expect(decode(Packet.dhcpPacket([]), .ipv4).summary == "ipv4, udp")
    }

    @Test func `a DHCP message that an ICMP error quotes is cut short`() {
        let quoted = Packet.dhcpPacket(Self.discover).prefix(28)
        let tree = decode(Packet.ipv4(1, Packet.icmp(3, 3, hex("00000000") + quoted)), .ipv4)
        #expect(tree.summary == "ipv4, icmp, ipv4, udp, dhcp (cut short)")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    // MARK: Fixed fields

    /// Each a type and a length.
    static let hardware: [[UInt8]] = [[1, 6], [6, 6], [1, 5], [1, 8], [32, 0], [1, 15], [1, 16], [1, 17], [1, 255]]

    @Test(arguments: zip(hardware, [
        ["clientHardware 56..<62 = 00:00:5e:00:53:01", "hardwarePadding 62..<72 = bytes"],
        ["clientHardware 56..<62 = bytes", "hardwarePadding 62..<72 = bytes"],
        ["clientHardware 56..<61 = bytes", "hardwarePadding 61..<72 = bytes"],
        ["clientHardware 56..<64 = bytes", "hardwarePadding 64..<72 = bytes"],
        ["hardwarePadding 56..<72 = bytes"],
        ["clientHardware 56..<71 = bytes", "hardwarePadding 71..<72 = bytes"],
        ["clientHardware 56..<72 = bytes"],
        ["clientHardware 56..<72 = bytes"],
        ["clientHardware 56..<72 = bytes"],
    ]))
    func `the hardware address is as long as the message says, within its field`(hardware: [UInt8], fields: [String]) {
        let message = Packet.dhcp([0xFF], hardware: (hardware[0], hardware[1]))
        let tree = decode(Packet.dhcpPacket(message), .ipv4)
        #expect(tree.summary == "ipv4, udp, dhcp")
        let lines = tree.outline(.dhcp).split(separator: "\n")
        #expect(lines.filter { $0.contains("- clientHardware") || $0.contains("- hardwarePadding") }
            .map { String($0.dropFirst(4)) } == fields)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a name that fills its field has no zero after it, and what follows a zero is not the name`() throws {
        let whole = [UInt8](repeating: 0x61, count: 64)
        let tree = decode(
            Packet.dhcpPacket(Packet.dhcp([0xFF], serverName: whole, bootFile: hex("62 00 63 64"))),
            .ipv4
        )
        let dhcp = try #require(tree.layer(.dhcp))
        #expect(dhcp.field(.dhcp(.serverName))?.range == 72 ..< 136)
        #expect(dhcp.field(.dhcp(.bootFile))?.value == .text(ObservedString("b")))
        #expect(dhcp.everyPart(.dhcp(.textPadding)).map(\.range) == [137 ..< 264])
    }

    @Test func `text that is not UTF-8 is mended, and its field is all of its bytes`() throws {
        let tree = decode(Packet.dhcpPacket(Packet.dhcp(Packet.option(12, hex("61 ff 62")) + [0xFF])), .ipv4)
        let name = try #require(tree.layer(.dhcp)?.field(.dhcp(.hostName)))
        #expect(name.value == .text(ObservedString("a\u{FFFD}b")))
        #expect(name.range == 270 ..< 273)
    }

    // MARK: BOOTP

    @Test func `a message without the four bytes before the options is one of BOOTP`() {
        // An option past the end and an overload would be faults in options, and are not options here.
        let message = Packet.dhcp(hex("340103 05ff"), serverName: hex("61"), cookie: hex("63825364"))
        let tree = decode(Packet.dhcpPacket(message), .ipv4)
        #expect(tree.summary == "ipv4, udp, dhcp")
        #expect(tree.outline(.dhcp).split(separator: "\n").suffix(4).joined(separator: "\n") == """
          - serverName 72..<73 = "a"
          - textPadding 73..<136 = bytes
          - textPadding 136..<264 = bytes
          - vendorArea 264..<273 = bytes
        """)
    }

    @Test(arguments: [(4, LayerFieldValue.text(ObservedString("a"))), (5, .hidden)])
    func `the names of a cut BOOTP message are read once its four bytes are here`(missing: Int, name: LayerFieldValue) {
        let message = Packet.dhcp([5, 6, 7, 8], serverName: hex("61"), cookie: [1, 2, 3, 4])
        let whole = Packet.dhcpPacket(message)
        let tree = decode(Array(whole.dropLast(missing)), .ipv4, originalLength: whole.count)
        #expect(tree.summary == "ipv4, udp, dhcp (cut short)")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        #expect(tree.layer(.dhcp)?.field(.dhcp(.serverName))?.value == name)
    }
}

/// What makes a message malformed.
extension DHCPReaderTests {
    static func faulty(_ name: String, _ options: String, _ summary: String = "optionLength") -> Case {
        Case(name, Packet.dhcp(hex(options)), "ipv4, udp, dhcp" + (summary.isEmpty ? "" : " (malformed \(summary))"))
    }

    static let faults: [Case] = [
        Case("nothing after its fixed fields", Packet.dhcp([], cookie: []), "ipv4, udp, dhcp (malformed endsInside)"),
        Case("half of the four bytes", Packet.dhcp([], cookie: [99, 130]), "ipv4, udp, dhcp (malformed endsInside)"),
        Case("the first of its fields", Array(discover.prefix(3)), "ipv4, udp, dhcp (malformed endsInside)"),
        Case("the start of a name", Array(discover.prefix(100)), "ipv4, udp, dhcp (malformed endsInside)"),
        faulty("no options", "", ""),
        faulty("options without an end", "350101", ""),
        faulty("an option with no room for its length", "350101 0c", "endsInside"),
        faulty("an option one past the end", "0c 02 61"),
        faulty("an option to the end", "0c 02 61 62", ""),
        faulty("an option far past the end", "fe ff 61"),
        faulty("a fault after the end option", "ff 0c 02 61", ""),
        faulty("a mask of three bytes", "01 03 ffffff ff"),
        faulty("a message type of none", "35 00 ff"),
        faulty("half an address in a list", "06 06 c0000235 c633 ff"),
        faulty("a host name of none", "0c 00 ff"),
        faulty("an identifier of its type only", "3d 01 00 ff"),
        faulty("an option of none that has no layout here", "50 00 ff", ""),
    ]

    @Test(arguments: faults)
    func `a message is held to its lengths`(_ test: Case) {
        let tree = decode(Packet.dhcpPacket(test.packet), .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a malformed option leaves the options before it, its length and the bytes left`() {
        let message = Packet.dhcp(hex("350101 01 03 ffffff ff"))
        let lines = decode(Packet.dhcpPacket(message), .ipv4).outline(.dhcp).split(separator: "\n")
        #expect(lines.drop { !$0.contains("- options") }.joined(separator: "\n") == """
          - options 268..<273
            - option 268..<271
              - optionCode 268..<269 = 53
              - optionLength 269..<270 = 1 bytes (1)
              - messageType 270..<271 = 1
            - option 271..<273
              - optionCode 271..<272 = 1
              - optionLength 272..<273 = 3 bytes (3)
          - undecoded 273..<277 = hidden
        """)
    }

    /// In the first fragment of a datagram that says no length of its own, only the End option says that the message is
    /// whole. What follows it, and what a BOOTP message has, may go on.
    @Test(arguments: [("350101 ff", ""), ("350101", " (cut short)"), ("350101 ff 00", "")])
    func `a message with no known end is whole once its End option is here`(options: String, condition: String) {
        let datagram = Packet.udp(Packet.dhcp(hex(options)), length: 0, to: 67)
        let first = Packet.fragmentHeader(next: 17, offset: 0, hasMore: true)
        let tree = decode(Packet.ipv6(44, first + datagram), .ipv6)
        #expect(tree.summary == "ipv6, udp, dhcp" + condition)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }
}
