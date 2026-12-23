// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// What of an HTTP message is hidden: its place and its length are known, and its text is nowhere in the tree. The
/// secrets here are made up, and no expected text holds one.
@Suite("Layers: HTTP secrets")
struct HTTPSecretsTests {
    /// The only header of a request.
    static func header(_ line: String) throws -> LayerField {
        let tree = decode(Packet.httpPacket(Packet.http("GET / HTTP/1.1", line)), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        return try #require(tree.layer(.http)?.field(.http(.header)))
    }

    /// The parts of a header's value, or of a request's target: the text of one that is shown, and the name and the
    /// length of one that is hidden.
    static func parts(_ fields: [LayerField]) -> [String] {
        let names: Set<LayerFieldName> = [
            .http(.target), .http(.headerValue), .http(.query), .http(.userInformation),
        ]
        return fields.filter { names.contains($0.name) }.map { field in
            guard case let .text(text) = field.value else { return "\(field.name.parts.name) \(field.range.count)" }
            return text.untrusted
        }
    }

    // MARK: Headers

    static let hidden = [
        "Authorization", "Proxy-Authorization", "Cookie", "Set-Cookie", "authorization", "COOKIE", "sEt-cOoKiE",
        "WWW-Authenticate", "Authentication-Info", "X-Auth-Token", "Private-Token", "X-Amz-Security-Token",
        "X-Amz-Credential", "X-CSRF-Check", "X-XSRF-Check", "DPoP", "X-Assertion-JWT", "X-Api-Key", "apikey", "X-OTP",
        "X-Password", "X-Pwd", "X-Client-Secret", "Session-Id", "X-Hub-Signature-256", "Sec-WebSocket-Protocol",
        String(repeating: "a", count: 65),
    ]

    @Test(arguments: hidden)
    func `the value of a header that carries a credential is hidden`(name: String) throws {
        let header = try Self.header(name + ": made up, and more")
        #expect(header.first(.http(.headerName))?.value == .text(ObservedString(name)))
        #expect(header.first(.http(.headerValue))?.value == .hidden)
        #expect(Self.parts(header.parts) == ["headerValue 17"])
        #expect(header.range == 56 ..< 56 + name.count + 21)
    }

    @Test func `every word is tried by a header that has no other`() {
        for word in HTTPSecrets.nameWords {
            let names = Self.hidden.map { $0.lowercased() }.filter { $0.contains(word) }
            #expect(names.contains { name in HTTPSecrets.nameWords.count { name.contains($0) } == 1 }, "\(word)")
        }
    }

    @Test(arguments: [
        "Host", "Accept", "User-Agent", "Content-Type", "Content-Length", "Connection", "Keep-Alive", "Location",
        "Referer", "Server", "Upgrade", "Sec-WebSocket-Version", "X-Request-Id", "Coo-kie", "X-Tok-en", "aut",
        String(repeating: "a", count: 64),
    ])
    func `the value of any other header is shown`(name: String) throws {
        #expect(try Self.parts(Self.header(name + ": this and that").parts) == ["this and that"])
    }

    // MARK: Addresses

    /// Values, and what is shown and hidden of each.
    static let values: [(String, [String])] = [
        ("https://example.com/a?b=made-up", ["https://example.com/a", "query 10"]),
        ("/a?b", ["/a", "query 2"]),
        ("?b=made-up", ["query 10"]),
        ("/a#made-up", ["/a", "query 8"]),
        ("#", ["query 1"]),
        ("a? b, c", ["a", "query 6"]),
        ("/?a#b", ["/", "query 4"]),
        // How a structured field says no and yes, and what only looks like it.
        ("?0", ["?0"]),
        ("?1", ["?1"]),
        ("?2", ["query 2"]),
        ("?01", ["query 3"]),
        ("a?0", ["a", "query 2"]),
        // A name and a password stand between two slashes and an at sign.
        ("https://made:up@example.com/a", ["https://", "userInformation 21"]),
        ("//made-up@example.com", ["//", "userInformation 19"]),
        ("http:////made-up@example.com", ["http:////", "userInformation 19"]),
        ("//@", ["//", "userInformation 1"]),
        ("<https://example.com/a>, <https://made:up@example.com/b>; rel=\"next\"", [
            "<https://example.com/a>, <https://", "userInformation 34",
        ]),
        ("https://made:up@example.com/?b", ["https://", "userInformation 22"]),
        ("https://example.com/?b=//made:up@example.com", ["https://example.com/", "query 24"]),
        // An at sign anywhere else is only that.
        ("a@example.com", ["a@example.com"]),
        ("@", ["@"]),
        ("/@", ["/@"]),
        ("/a/b@c", ["/a/b@c"]),
        ("//a/b@c", ["//a/b@c"]),
        ("//a b@c", ["//a b@c"]),
        ("//a\tb@c", ["//a\tb@c"]),
        ("//a\"b@c", ["//a\"b@c"]),
        ("//a<b@c", ["//a<b@c"]),
        ("//a>b@c", ["//a>b@c"]),
    ]

    @Test(arguments: values)
    func `a value is shown up to a query, a fragment or a user name in it`(value: String, parts: [String]) throws {
        #expect(try Self.parts(Self.header("Referer: " + value).parts) == parts)
    }

    static let targets: [(String, [String])] = [
        ("/a", ["/a"]),
        ("*", ["*"]),
        ("example.com:443", ["example.com:443"]),
        ("/a?b=made-up", ["/a", "query 10"]),
        ("/a?", ["/a", "query 1"]),
        ("/a?b?c#d", ["/a", "query 6"]),
        ("/a#b", ["/a", "query 2"]),
        ("?", ["query 1"]),
        ("http://example.com/a?b", ["http://example.com/a", "query 2"]),
        ("http://made:up@example.com/a?b", ["http://", "userInformation 23"]),
        ("made:up@example.com:443", ["userInformation 23"]),
        ("/a@b", ["/a@b"]),
        ("/a//b@c", ["/a//", "userInformation 3"]),
    ]

    @Test(arguments: targets)
    func `a request's target is shown up to its query or its user name`(target: String, parts: [String]) throws {
        let tree = decode(Packet.httpPacket(Packet.http("GET \(target) HTTP/1.1")), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        #expect(try Self.parts(#require(tree.layer(.http)).fields) == parts)
    }

    @Test func `a host is an address without its two slashes`() throws {
        #expect(try Self.parts(Self.header("Host: example.com:8080").parts) == ["example.com:8080"])
        for name in ["Host", "hOST"] {
            #expect(try Self.parts(Self.header(name + ": made:up@example.com").parts) == ["userInformation 19"])
        }
        #expect(try Self.parts(Self.header("Hosts: a@example.com").parts) == ["a@example.com"])
    }

    // MARK: Lines

    @Test func `the lines a hidden value goes on in are hidden too`() throws {
        #expect(try Self.parts(Self.header("Cookie: a=1;\r\n b=2\r\n\t c=3").parts) == [
            "headerValue 4", "headerValue 3", "headerValue 3",
        ])
        #expect(try Self.parts(Self.header("Referer: /a?b\r\n c\r\n d").parts) == [
            "/a", "query 2", "query 1", "query 1",
        ])
        #expect(try Self.parts(Self.header("X-Note: a\r\n b?c\r\n d").parts) == ["a", "b", "query 2", "query 1"])
        #expect(try Self.parts(Self.header("Referer: //a:b@c\r\n d").parts) == [
            "//", "userInformation 5", "userInformation 1",
        ])
    }

    /// The same made-up word in every place that is hidden, and in none that is not.
    static let messages: [[UInt8]] = [
        Packet.http(
            "GET /a?made-up HTTP/1.1", "Host: made-up@a", "Authorization: made-up", "Cookie: a\r\n made-up",
            "A: ?made-up", "Referer: http://made-up@a"
        ),
        Packet.http("GET /made-up /a HTTP/1.1", "Accept: a"),
        Packet.http("HTTP/1.1 200 OK", "Set-Cookie: a=made-up", " Path=/made-up", "Bad : made-up", "Date: made-up"),
        Packet.http("HTTP/1.1 200 OK", "Bad: made-up\r"),
        Array("GET /made-up".utf8),
        Array("GET / HTTP/1.1\r\nAccept: made-up".utf8),
        Array("GET / HTTP/1.1\r\nmade-up".utf8),
        Array("GET / HTTP/1.1\r\n".utf8)
            + [[UInt8]](repeating: Array("A: a\r\n".utf8), count: LayerLimits.headerLines).flatMap(\.self)
            + Array("B: made-up\r\n\r\n".utf8),
    ]

    @Test(arguments: messages)
    func `a hidden text is nowhere in the tree but in the packet's bytes`(message: [UInt8]) throws {
        #expect(String(bytes: message, encoding: .utf8)?.contains("made-up") == true)
        let tree = decode(Packet.httpPacket(message), .ipv4)
        let http = try #require(tree.layer(.http))
        #expect(!http.fields.isEmpty)
        for leaf in tree.everyLeaf {
            if case let .text(text) = leaf.value {
                #expect(!text.untrusted.contains("made-up"), "\(leaf.name)")
            }
        }
        #expect(!tree.outline.contains("made-up"))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }
}
