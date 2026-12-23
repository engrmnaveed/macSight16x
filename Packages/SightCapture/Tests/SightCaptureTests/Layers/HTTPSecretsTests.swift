// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// What of an HTTP message is hidden because a header's name or a scheme says so, over every line of a value: its place
/// and its length are known, and its text is nowhere in the tree. The secrets here are made up, and no expected text
/// holds one. What is hidden in an address is in `HTTPAddressTests`.
@Suite("Layers: HTTP secrets")
struct HTTPSecretsTests {
    /// The only header of a request.
    static func header(_ line: String) throws -> LayerField {
        let tree = decode(Packet.httpPacket(Packet.http("GET / HTTP/1.1", line)), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        return try #require(tree.layer(.http)?.field(.http(.header)))
    }

    /// The parts of a text in a message, such as a header's value or a request's target: the text of one that is shown,
    /// and the name and the length of one that is hidden.
    static func parts(_ fields: [LayerField]) -> [String] {
        let names: Set<LayerFieldName> = [
            .http(.target), .http(.reason), .http(.headerValue), .http(.query), .http(.userInformation),
            .http(.parameterValue),
        ]
        return fields.filter { names.contains($0.name) }.map { field in
            guard case let .text(text) = field.value else { return "\(field.name.parts.name) \(field.range.count)" }
            return text.untrusted
        }
    }

    // MARK: Names

    static let hidden = [
        "Authorization", "Proxy-Authorization", "Cookie", "Set-Cookie", "authorization", "COOKIE", "sEt-cOoKiE",
        "WWW-Authenticate", "Authentication-Info", "X-Auth-Token", "Private-Token", "X-Amz-Security-Token",
        "X-Amz-Credential", "X-CSRF-Check", "X-XSRF-Check", "DPoP", "X-Assertion-JWT", "X-Api-Key", "apikey", "X-OTP",
        "X-Password", "X-Pwd", "X-Client-Secret", "Session-Id", "X-Hub-Signature-256", "Sec-WebSocket-Protocol",
        String(repeating: "a", count: 65),
        "X-Bearer", "X-Ticket", "X-SAMLResponse", "PHPSESSID", "X-SID", "sid", "X-Pin", "PIN2", "X-PW", "Sig-Input",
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
        let names = Self.hidden.map { name in
            let name = name.lowercased()
            let alone = name.split { !$0.isLetter }.map(String.init)
            return SecretNames.words.filter(name.contains) + SecretNames.wordsAlone.filter(alone.contains)
        }
        for word in SecretNames.words + SecretNames.wordsAlone {
            #expect(names.contains([word]), "\(word)")
        }
    }

    @Test(arguments: [
        "Host", "Accept", "User-Agent", "Content-Type", "Content-Language", "Connection", "Keep-Alive", "Location",
        "Referer", "Server", "Upgrade", "Sec-WebSocket-Version", "X-Request-Id", "Coo-kie", "X-Tok-en", "aut",
        String(repeating: "a", count: 64),
        // Words that say something only alone, beside another letter.
        "X-Spin", "Pinned", "Inside", "Residence", "Design", "Signal", "Upward", "Pws",
    ])
    func `the value of any other header is shown`(name: String) throws {
        #expect(try Self.parts(Self.header(name + ": this and that").parts) == ["this and that"])
    }

    // MARK: Schemes

    static let schemes: [HTTPAddressTests.Value] = [
        ("Basic made-up", ["headerValue 13"]),
        ("bEARER made-up", ["headerValue 14"]),
        ("Bearer\tmade-up", ["headerValue 14"]),
        ("Basic\r\n made-up", ["headerValue 5", "headerValue 7"]),
        ("\r\n \r\n Bearer made-up", ["headerValue 14"]),
        ("\r\n Bearer\r\n made-up", ["headerValue 6", "headerValue 7"]),
        // The scheme has to be the first word, and not all of the value.
        ("Basic", ["Basic"]),
        ("\r\n Basic", ["Basic"]),
        ("Basics a", ["Basics a"]),
        ("Bear a", ["Bear a"]),
        ("a Basic b", ["a Basic b"]),
    ]

    @Test(arguments: schemes)
    func `a credential after its scheme is hidden in any header`(value: String, parts: [String]) throws {
        #expect(try Self.parts(Self.header("X-Note: " + value).parts) == parts)
    }

    // MARK: Lines

    static let folded: [HTTPAddressTests.Value] = [
        ("Cookie: a=1;\r\n b=2\r\n\t c=3", ["headerValue 4", "headerValue 3", "headerValue 3"]),
        ("Referer: /a?b\r\n c\r\n d", ["/a", "query 2", "query 1", "query 1"]),
        ("X-Note: a\r\n b?c\r\n d", ["a", "b", "query 2", "query 1"]),
        ("Referer: //a:b@c\r\n d", ["//", "userInformation 5", "userInformation 1"]),
        ("Referer: /a;session=b\r\n c", ["/a;session=", "parameterValue 1", "parameterValue 1"]),
        // Only alone is it how a structured field says no or yes.
        ("X-Note: ?1\r\n 2", ["query 2", "query 1"]),
        ("X-Note:\r\n ?1", ["query 2"]),
    ]

    @Test(arguments: folded)
    func `the lines after a hidden one are hidden too`(header: String, parts: [String]) throws {
        #expect(try Self.parts(Self.header(header).parts) == parts)
    }

    static let brokenOff: [HTTPAddressTests.Value] = [
        ("Host:\r\n made:up@example.com", ["userInformation 19"]),
        ("Host: made:up\r\n @example.com", ["userInformation 7", "userInformation 12"]),
        ("Referer: https://\r\n made:up@example.com", ["https://", "userInformation 19"]),
        ("Referer: https:/\r\n /made:up@example.com", ["https:/", "/", "userInformation 19"]),
        ("Referer: https://made\r\n :up\r\n @example.com", [
            "https://", "userInformation 4", "userInformation 3", "userInformation 12",
        ]),
        ("Referer: https://made \t\r\n\t :up@example.com", ["https://", "userInformation 4", "userInformation 15"]),
        ("Referer: /a;sess\r\n ion=made-up", ["/a;sess", "ion=", "parameterValue 7"]),
        ("Referer: /a;session\r\n =made-up", ["/a;session", "=", "parameterValue 7"]),
        ("Referer: /a;session=\r\n made-up", ["/a;session=", "parameterValue 7"]),
        ("Referer: https://example.com\r\n /a@b", ["https://example.com", "/a@b"]),
    ]

    /// An address may be broken off at any place, and only a later line says that a user name was in it.
    @Test(arguments: brokenOff)
    func `a value is looked through over all of its lines`(header: String, parts: [String]) throws {
        #expect(try Self.parts(Self.header(header).parts) == parts)
    }

    static let unfinished: [HTTPAddressTests.Value] = [
        ("Referer: https://made-up\r\n", ["https://", "userInformation 7"]),
        ("Referer: https://made-up\r\nA", ["https://made-up"]),
        ("Referer: https://made-up\r\n ", ["https://", "userInformation 7"]),
        ("Referer: https://made-up\r\n @exam", ["https://", "userInformation 7"]),
        // The white space may be at the end of its line, and the at sign in the next.
        ("Referer: https://made-up\r\n a \t", ["https://", "userInformation 7"]),
        ("Referer: https://made-up\r\n a \r", ["https://", "userInformation 7"]),
        ("Referer: https://made-up\r\n a b", ["https://made-up"]),
        ("Referer: https://example.com\r\n /a@b", ["https://example.com"]),
        ("Referer: https://example.com/a\r\n", ["https://example.com/a"]),
        ("Host: made-up\r\n", ["userInformation 7"]),
        ("Accept: a\r\n", ["a"]),
        // What follows ends the user name's place, or is the name of a parameter.
        ("Referer: https://a%3Fb\r\n", ["https://", "userInformation 5"]),
        ("Referer: /a;session\r\n =made-up", ["/a;session"]),
    ]

    /// When the next line is not here, the at sign may be in it.
    @Test(arguments: unfinished)
    func `a user name that may go on in a line that is not here is hidden`(header: String, parts: [String]) throws {
        let message = Array(("GET / HTTP/1.1\r\n" + header).utf8)
        let tree = decode(Packet.httpPacket(message), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http (cut short)")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        #expect(try Self.parts(#require(tree.layer(.http)?.field(.http(.header))).parts) == parts)
    }

    /// The line with the at sign is the first that is not read.
    @Test func `a value is looked through past the most lines that are read`() throws {
        let lines = [String](repeating: "\r\n made", count: LayerLimits.headerLines - 1).joined()
        let header = try Self.header("Referer: https://" + lines + "\r\n -up@example.com")
        #expect(Self.parts(header.parts) == ["https://"] + [String](
            repeating: "userInformation 4",
            count: LayerLimits.headerLines - 1
        ))
    }

    // MARK: The whole tree

    /// The same made-up word in every place that is hidden, and in none that is not.
    static let messages: [[UInt8]] = [
        Packet.http(
            "GET /a?made-up HTTP/1.1", "Host: made-up@a", "Authorization: made-up", "Cookie: a\r\n made-up",
            "A: ?made-up", "Referer: http://made-up@a", "B: basic made-up", "C: /a;session=made-up;b=c"
        ),
        Packet.http("GET /made-up /a HTTP/1.1", "Accept: a"),
        Packet.http("HTTP/1.1 302 See /a?made-up", "Location: /a;token=made-up"),
        Packet.http("HTTP/1.1 200 OK", "Set-Cookie: a=made-up", " Path=/made-up", "Bad : made-up", "Date: made-up"),
        Packet.http("HTTP/1.1 200 OK", "Bad: made-up\r"),
        Packet.http("HTTP/1.1 100 Continue") + Packet.http("HTTP/1.1 200 OK", "Set-Cookie: a=made-up"),
        Packet.http("GET / HTTP/1.1") + Packet.http("GET /?made-up HTTP/1.1", "Cookie: made-up"),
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
        #expect(!tree.showsText("made-up"))
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }
}
