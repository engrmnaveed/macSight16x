// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
import Testing

private typealias Hello = ClientHelloBuilder
private typealias Extension = ClientHelloBuilder.Extension

/// The hello with one extension changed, or removed when `replacement` is nil.
private func hello(replacing type: UInt16, with replacement: Extension?) -> Hello {
    var hello = Hello()
    hello.extensions = (hello.extensions ?? []).compactMap { item in
        Hello.type(of: item) == type ? replacement : item
    }
    return hello
}

private func hello(adding item: Extension) -> Hello {
    var hello = Hello()
    hello.extensions = (hello.extensions ?? []) + [item]
    return hello
}

extension ClientHelloBuilder {
    static func type(of item: Extension) -> UInt16 {
        switch item {
        case .serverNameList: serverNameType
        case .protocolList: protocolsType
        case .versions: versionsType
        case .echOuter, .echType: echType
        case let .other(type, _): type
        }
    }
}

@Suite("ClientHello: what is taken")
struct TLSClientHelloSummaryTests {
    @Test func `a plain hello gives its server name, protocols and version`() throws {
        let summary = try #require(readHello(Hello().bytes).summary)

        #expect(summary.serverName == ObservedString("www.example.com"))
        #expect(!summary.hasUnusableServerName)
        #expect(!summary.offersEncryptedClientHello)
        #expect(summary.protocolTexts == ["h2", "http/1.1"])
        #expect(summary.applicationProtocolsNotKept == 0)
        #expect(summary.highestVersion == .tls13)
    }

    @Test func `a browser-like hello with GREASE and a large key share is read`() throws {
        let summary = try #require(readHello(Hello.browserLike().bytes).summary)

        #expect(summary.serverName == ObservedString("www.example.com"))
        #expect(summary.offersEncryptedClientHello)
        #expect(summary.protocolTexts == ["h2", "http/1.1"])
        #expect(summary.highestVersion == .tls13)
    }

    /// Real ECH is designed to be hard to tell from a GREASE extension (RFC 9849 §6.2, §10.10.4), and the parser draws
    /// no conclusion about whether a name beside the extension is a cover name or a real one. It gives the name as it
    /// is on the wire, and says only that ECH is offered.
    @Test func `the name on the wire is given as it is, with Encrypted Client Hello or without`() throws {
        let with = try #require(readHello(hello(adding: Hello.typicalECH).bytes).summary)
        let without = try #require(readHello(Hello().bytes).summary)

        #expect(with.serverName == ObservedString("www.example.com"))
        #expect(with.offersEncryptedClientHello)
        #expect(without.serverName == ObservedString("www.example.com"))
        #expect(!without.offersEncryptedClientHello)
    }

    @Test func `a hello with Encrypted Client Hello and no server name is still flagged`() throws {
        var hello = hello(replacing: Hello.serverNameType, with: nil)
        hello.extensions? += [Hello.typicalECH]
        let summary = try #require(readHello(hello.bytes).summary)

        #expect(summary.serverName == nil)
        #expect(summary.offersEncryptedClientHello)
    }

    @Test func `a hello with no server name has none`() throws {
        let summary = try #require(readHello(hello(replacing: Hello.serverNameType, with: nil).bytes).summary)

        #expect(summary.serverName == nil)
        #expect(!summary.hasUnusableServerName)
    }

    @Test func `a hello with no extensions block is read, with no name, at its legacy version`() throws {
        var hello = Hello()
        hello.extensions = nil
        hello.legacyVersion = 0x0301
        let summary = try #require(readHello(hello.bytes).summary)

        #expect(summary.serverName == nil)
        #expect(summary.applicationProtocols.isEmpty)
        #expect(summary.highestVersion == .tls10)
    }

    @Test func `the server name is lowercased and its final dot is dropped`() throws {
        let upper = try #require(readHello(hello(replacing: 0, with: .serverName("WWW.Example.COM")).bytes).summary)
        let dotted = try #require(readHello(hello(replacing: 0, with: .serverName("www.example.com.")).bytes).summary)

        #expect(upper.nameText == "www.example.com")
        #expect(dotted.nameText == "www.example.com")
    }

    static let usableNames = [
        "example", "_acme-challenge.example.com", "a-b_c.example", "x.example",
        String(repeating: "a", count: 63) + ".example",
        [String](repeating: String(repeating: "a", count: 63), count: 3).joined(separator: ".") + "."
            + String(repeating: "b", count: 53) + ".example",
    ]

    @Test(arguments: usableNames)
    func `a name of letters, digits, hyphens, underscores and dots between labels is given`(name: String) throws {
        let summary = try #require(readHello(hello(replacing: 0, with: .serverName(name)).bytes).summary)
        #expect(summary.nameText == name)
        #expect(!summary.hasUnusableServerName)
    }

    static let unusableNames: [[UInt8]] = [
        Array("www example.com".utf8), Array("*.example.com".utf8), Array(".example.com".utf8),
        Array("www..example.com".utf8), Array("example.com..".utf8), Array(".".utf8),
        Array("192.0.2.1".utf8), Array("host.1a".utf8), Array("1".utf8),
        Array("[2001:db8::1]".utf8), Array("caf\u{E9}.example".utf8), [0x61, 0x00, 0x62], [0x61, 0x0A],
        Array("a/b.example".utf8), Array("xn--caf-dma.example\u{7F}".utf8),
        Array((String(repeating: "a", count: 64) + ".example").utf8),
        Array(([String](repeating: String(repeating: "a", count: 63), count: 3).joined(separator: ".") + "."
                + String(repeating: "b", count: 54) + ".example").utf8),
    ]

    @Test(arguments: unusableNames)
    func `a name with any other byte, an empty label, past DNS's lengths or read as an address is counted, never given`(
        name: [UInt8]
    ) {
        let entry: (type: UInt8, name: [UInt8]) = (0, name)
        let summary = readHello(hello(replacing: 0, with: .serverNameList([entry])).bytes).summary
        #expect(summary?.serverName == nil)
        #expect(summary?.hasUnusableServerName == true)
    }

    @Test func `printable protocol names are kept, at most eight, and the rest counted`() throws {
        let names: [[UInt8]] = [
            Array("h2".utf8), [0x0A, 0x0A], Array("http/1.1".utf8), Array("with space".utf8), [0x68, 0x80],
            Array("a".utf8), Array("b".utf8), Array("c".utf8), Array("d".utf8), Array("e".utf8), Array("f".utf8),
            Array("g".utf8), Array(String(repeating: "~", count: 255).utf8),
        ]
        let summary = try #require(readHello(hello(replacing: 16, with: .protocolList(names)).bytes).summary)

        #expect(summary.protocolTexts == ["h2", "http/1.1", "a", "b", "c", "d", "e", "f"])
        #expect(summary.applicationProtocolsNotKept == 5)
    }

    @Test func `a protocol name is kept only if every byte is 0x21 to 0x7E, so not the space or DEL`() throws {
        var printable = 0
        for value in 0 ... 255 {
            let byte = UInt8(value)
            let names: [[UInt8]] = [[UInt8(ascii: "h"), byte]]
            let summary = try #require(readHello(hello(replacing: 16, with: .protocolList(names)).bytes).summary)
            if (0x21 ... 0x7E).contains(value) {
                printable += 1
                #expect(summary.protocolTexts == ["h" + String(UnicodeScalar(byte))], "byte \(byte)")
                #expect(summary.applicationProtocolsNotKept == 0, "byte \(byte)")
            } else {
                #expect(summary.protocolTexts.isEmpty, "byte \(byte)")
                #expect(summary.applicationProtocolsNotKept == 1, "byte \(byte)")
            }
        }
        #expect(printable == 94)
    }

    @Test(arguments: [
        ([0x2A2A, 0x0304, 0x0303], TLSProtocolVersion.tls13),
        ([0x0303, 0x0302], .tls12),
        ([0x0302, 0x0303, 0x0301], .tls12),
        ([0x7F1C, 0x0304], .tls13),
        ([0x0305], TLSProtocolVersion(rawValue: 0x0305)),
        ([0xFAFA], nil),
        ([0xFEFD, 0x7F17], nil),
    ] as [([UInt16], TLSProtocolVersion?)])
    func `the highest version comes from supported versions, outside the TLS 1.x family ignored`(
        versions: [UInt16],
        expected: TLSProtocolVersion?
    ) throws {
        var hello = hello(replacing: 43, with: .versions(versions))
        hello.legacyVersion = 0x0301
        let summary = try #require(readHello(hello.bytes).summary)
        #expect(summary.highestVersion == expected)
    }

    @Test(arguments: [(0x0303, TLSProtocolVersion.tls12), (0x0300, .ssl30), (0x0200, nil), (0xFEFD, nil)]
        as [(UInt16, TLSProtocolVersion?)])
    func `without supported versions the legacy version is the highest`(legacy: UInt16, expected: TLSProtocolVersion?)
        throws
    {
        var hello = hello(replacing: 43, with: nil)
        hello.legacyVersion = legacy
        let summary = try #require(readHello(hello.bytes).summary)
        #expect(summary.highestVersion == expected)
    }

    @Test func `extensions Sight does not read may repeat`() {
        let hello = hello(adding: .other(0xAAAA, [1])).withExtension(.other(0xAAAA, [2]))
        #expect(readHello(hello.bytes).summary?.nameText == "www.example.com")
    }

    @Test(arguments: [
        Extension.serverName("www.example.org"), .protocols(["h3"]), .versions([0x0304]), Hello.typicalECH,
        .echType(0, rest: [0, 1, 0, 1, 9, 0, 0, 0, 1, 0xEE]),
    ])
    func `a repeated server name, ALPN, supported versions or ECH extension is malformed`(item: ClientHelloBuilder
        .Extension)
    {
        var hello = Hello()
        hello.extensions = [Hello.typicalECH] + (hello.extensions ?? []) + [item]
        #expect(readHello(hello.bytes) == .malformed(.repeatedExtension))
    }
}

extension ClientHelloBuilder {
    func withExtension(_ item: Extension) -> ClientHelloBuilder {
        var copy = self
        copy.extensions = (extensions ?? []) + [item]
        return copy
    }
}

@Suite("ClientHello: the body's fields")
struct TLSClientHelloBodyTests {
    @Test func `a session id of 32 bytes is read, and 33 is malformed`() {
        var hello = Hello()
        hello.sessionID = [UInt8](repeating: 1, count: 32)
        #expect(readHello(hello.bytes).summary != nil)
        hello.sessionID = [UInt8](repeating: 1, count: 33)
        #expect(readHello(hello.bytes) == .malformed(.sessionID))
        hello.sessionID = []
        #expect(readHello(hello.bytes).summary != nil)
    }

    @Test func `one cipher suite is read, and none or an odd length is malformed`() {
        var hello = Hello()
        hello.cipherSuites = [0x1301]
        #expect(readHello(hello.bytes).summary != nil)
        hello.cipherSuites = []
        #expect(readHello(hello.bytes) == .malformed(.cipherSuites))
        var body = Hello().body().bytes
        let field = 2 + 32 + 1 + 32
        body = Array(body[..<field]) + [0, 7] + [UInt8](repeating: 0x13, count: 7) + Array(body[(field + 8)...])
        #expect(readHello(Self.wrap(body)) == .malformed(.cipherSuites))
    }

    @Test func `one compression method is read, and none is malformed`() {
        var hello = Hello()
        hello.compressionMethods = [0, 1]
        #expect(readHello(hello.bytes).summary != nil)
        hello.compressionMethods = []
        #expect(readHello(hello.bytes) == .malformed(.compressionMethods))
    }

    @Test func `an extensions block of 8 bytes is read, and one of 7 or one that does not fill the hello is not`() {
        var hello = Hello()
        hello.extensions = [.other(0xAAAA, [1, 2, 3, 4])]
        #expect(readHello(hello.bytes).summary != nil)
        hello.extensions = [.other(0xAAAA, [1, 2, 3])]
        #expect(readHello(hello.bytes) == .malformed(.extensionsBlock))
        hello = Hello()
        hello.trailing = [0]
        #expect(readHello(hello.bytes) == .malformed(.extensionsBlock))
        // A whole extension after the block's stated end is still outside the block.
        hello.trailing = [0xAA, 0xAA, 0, 0]
        #expect(readHello(hello.bytes) == .malformed(.extensionsBlock))
        hello.extensions = nil
        #expect(readHello(hello.bytes) == .malformed(.extensionsBlock))
        hello.trailing = [0, 0]
        #expect(readHello(hello.bytes) == .malformed(.extensionsBlock))
    }

    @Test func `an extension whose data runs past the block is malformed`() {
        var hello = Hello()
        hello.extensions = [.other(0xAAAA, [1, 2, 3, 4])]
        var body = hello.body().bytes
        let dataLength = body.count - 4 - 2
        body = body.setting(5, at: dataLength, width: 2)
        #expect(readHello(Self.wrap(body)) == .malformed(.extensionData))
        body = body.setting(2, at: dataLength, width: 2)
        #expect(readHello(Self.wrap(body)) == .malformed(.extensionsBlock))
    }

    @Test func `a hello shorter than its fixed fields is malformed`() {
        var hello = Hello()
        hello.extensions = nil
        hello.sessionID = []
        hello.cipherSuites = [0x1301]
        let shortest = hello.body().bytes
        #expect(shortest.count == 41)
        #expect(readHello(Self.wrap(shortest)).summary != nil)
        #expect(readHello(Self.wrap(Array(shortest.dropLast()))) == .malformed(.helloTooShort))
        #expect(readHello(Self.wrap([])) == .malformed(.helloTooShort))
    }

    @Test func `the server name extension holds exactly one host_name entry`() {
        let two = Extension.serverNameList([(0, Array("a.example".utf8)), (0, Array("b.example".utf8))])
        let other = Extension.serverNameList([(0, Array("a.example".utf8)), (1, Array("b.example".utf8))])
        let notHost = Extension.serverNameList([(1, Array("a.example".utf8))])
        let empty = Extension.serverNameList([(0, [])])
        let none = Extension.serverNameList([])
        let bare = Extension.other(0, [])
        let longList = Extension.serverNameList([(0, Array("a.example".utf8))], listLength: 13)
        let shortList = Extension.serverNameList([(0, Array("a.example".utf8))], listLength: 11)
        for item in [two, other, notHost, empty, none, bare, longList, shortList] {
            #expect(readHello(hello(replacing: 0, with: item).bytes) == .malformed(.serverName), "\(item)")
        }
    }

    @Test func `the ALPN extension is a list of non-empty names that fills it`() {
        let emptyName = Extension.protocolList([Array("h2".utf8), []])
        let none = Extension.protocolList([])
        let bare = Extension.other(16, [])
        let longList = Extension.protocolList([Array("h2".utf8)], listLength: 4)
        let shortList = Extension.protocolList([Array("h2".utf8)], listLength: 2)
        let oneByte = Extension.other(16, [0, 1, 0])
        for item in [emptyName, none, bare, longList, shortList, oneByte] {
            #expect(readHello(hello(replacing: 16, with: item).bytes) == .malformed(.applicationProtocols), "\(item)")
        }
    }

    @Test func `the supported versions extension is a list of two-byte versions that fills it`() {
        let empty = Extension.versions([])
        let odd = Extension.other(43, [3, 3, 4, 3])
        let long = Extension.versions([0x0304], listLength: 4)
        let short = Extension.versions([0x0304, 0x0303], listLength: 2)
        let bare = Extension.other(43, [])
        let tooMany = Extension.versions([UInt16](repeating: 0x0304, count: 128))
        for item in [empty, odd, long, short, bare, tooMany] {
            #expect(readHello(hello(replacing: 43, with: item).bytes) == .malformed(.supportedVersions), "\(item)")
        }
        let most = Extension.versions([UInt16](repeating: 0x0303, count: 127))
        #expect(readHello(hello(replacing: 43, with: most).bytes).summary?.highestVersion == .tls12)
    }

    @Test func `the ECH extension is an outer one that its fields fill`() {
        let inner = Extension.echType(1, rest: [])
        let innerWithFields = Extension.echType(1, rest: [0, 1, 0, 1, 9, 0, 0, 0, 1, 0xEE])
        let unknown = Extension.echType(2, rest: [0, 1, 0, 1, 9, 0, 0, 0, 1, 0xEE])
        let emptyPayload = Extension.echOuter(enc: [1, 2], payload: [])
        let bare = Extension.other(Hello.echType, [])
        let cut = Extension.echType(0, rest: [0, 1, 0, 1, 9, 0, 0, 0, 2, 0xEE])
        let extra = Extension.echType(0, rest: [0, 1, 0, 1, 9, 0, 0, 0, 1, 0xEE, 0xEE])
        for item in [inner, innerWithFields, unknown, emptyPayload, bare, cut, extra] {
            #expect(readHello(hello(adding: item).bytes) == .malformed(.encryptedClientHello), "\(item)")
        }
        let emptyEnc = Extension.echOuter(enc: [], payload: [1])
        #expect(readHello(hello(adding: emptyEnc).bytes).summary?.offersEncryptedClientHello == true)
    }

    /// A body in a handshake header and one record.
    static func wrap(_ body: [UInt8]) -> [UInt8] {
        let message = [1] + ByteWriter.encode(body.count, width: 3) + body
        return [22, 3, 1] + ByteWriter.encode(message.count, width: 2) + message
    }
}
