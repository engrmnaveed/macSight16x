// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// HTTP/1.1 messages: their first line and headers, which segments start one, and what makes one malformed. What is
/// hidden is in `HTTPSecretsTests`.
@Suite("Layers: HTTP")
struct HTTPReaderTests {
    typealias Case = PacketCase

    static let request = Packet.http(
        "GET /v1/items?id=7 HTTP/1.1", "Host: api.example.com", "Authorization: Bearer made-up", "Accept: */*"
    )

    @Test func `a request decodes to its whole tree`() {
        #expect(decode(Packet.httpPacket(Self.request), .ipv4).outline(.http) == """
        http 40..<138
          - method 40..<43 = "GET"
          - separator 43..<44 = bytes
          - target 44..<53 = "/v1/items"
          - query 53..<58 = hidden
          - separator 58..<59 = bytes
          - version 59..<67 = "HTTP/1.1"
          - lineEnd 67..<69 = bytes
          - header 69..<92
            - headerName 69..<73 = "Host"
            - separator 73..<75 = bytes
            - headerValue 75..<90 = "api.example.com"
            - lineEnd 90..<92 = bytes
          - header 92..<123
            - headerName 92..<105 = "Authorization"
            - separator 105..<107 = bytes
            - headerValue 107..<121 = hidden
            - lineEnd 121..<123 = bytes
          - header 123..<136
            - headerName 123..<129 = "Accept"
            - separator 129..<131 = bytes
            - headerValue 131..<134 = "*/*"
            - lineEnd 134..<136 = bytes
          - headersEnd 136..<138 = bytes
        """)
    }

    static let response = Packet.http(
        "HTTP/1.1 404 Not Found", "Content-Type:text/plain \t", "X-Note: one\r\n two", content: "gone"
    )

    @Test func `a response decodes to its whole tree, with a header in two lines, and its content stays as bytes`() {
        #expect(decode(Packet.httpPacket(Self.response), .ipv4).outline(.http) == """
        http 40..<116, may go on
          - version 40..<48 = "HTTP/1.1"
          - separator 48..<49 = bytes
          - statusCode 49..<52 = "404"
          - separator 52..<53 = bytes
          - reason 53..<62 = "Not Found"
          - lineEnd 62..<64 = bytes
          - header 64..<91
            - headerName 64..<76 = "Content-Type"
            - separator 76..<77 = bytes
            - headerValue 77..<87 = "text/plain"
            - lineEnd 87..<91 = bytes
          - header 91..<110
            - headerName 91..<97 = "X-Note"
            - separator 97..<99 = bytes
            - headerValue 99..<102 = "one"
            - lineEnd 102..<104 = bytes
            - separator 104..<105 = bytes
            - headerValue 105..<108 = "two"
            - lineEnd 108..<110 = bytes
          - headersEnd 110..<112 = bytes
          data 112..<116 not decoded: messageRest, may go on
        """)
    }

    /// Whole messages, for the tests that cut packets short.
    static let messages = [
        Case("an HTTP request", Packet.httpPacket(request), "ipv4, tcp, http"),
        Case("an HTTP response with content", Packet.httpPacket(response), "ipv4, tcp, http, data (messageRest)"),
        Case("a request to a proxy, with a name and a password", Packet.httpPacket(Packet.http(
            "PUT http://user:made-up@example.com/a HTTP/1.0", "Cookie: a=1;", "Referer: https://example.com/?b\r\n\t c",
            "X-Empty:", "X-Blank: \r\n \t", "Content-Length: 4", content: "?x=1"
        )), "ipv4, tcp, http, data (messageBody)"),
        Case(
            "a message whose lines end with a line feed",
            Packet.httpPacket(Array("POST / HTTP/1.1\nHost: a\nContent-Length: 1\n\n1".utf8)),
            "ipv4, tcp, http, data (messageBody)"
        ),
        Case("an HTTP response after another", Packet.httpPacket(HTTPFramingTests.continued), "ipv4, tcp, http, http"),
        Case("addresses in folded lines, and a request after content", Packet.httpPacket(Packet.http(
            "POST /a;b=c;session=made-up/d HTTP/1.1", "Host:\r\n user:made-up\r\n @example.com",
            "Referer: https:/\r\n /example.com/a%3B\r\n token%3D\r\n made-up", "X-Note:\r\n basic\r\n made-up",
            "Content-Length: 4", content: "goneGET /a?b HTTP/1.1\r\n\r\n"
        )), "ipv4, tcp, http, data (messageBody), http"),
        Case(
            "a message of more headers than are read",
            Packet.httpPacket(HostileMessages.headers(LayerLimits.headerLines + 2, "A: b")),
            "ipv4, tcp, http"
        ),
    ]

    // MARK: Which segments

    static func segment(_ text: String, _ rest: String) -> Case {
        Case(text.debugDescription, Packet.httpPacket(Array(text.utf8)), "ipv4, tcp" + rest)
    }

    static let segments: [Case] = [
        segment("GET / HTTP/1.1\r\n\r\n", ", http"),
        segment("GET / HTTP/1.0\r\n\r\n", ", http"),
        segment("GET / HTTP/1.9\n\n", ", http"),
        segment("M-SEARCH * HTTP/1.1\r\n\r\n", ", http"),
        segment("HTTP/1.1 200 OK\r\n\r\n", ", http"),
        segment("HTTP/1.1 ", ", http (cut short)"),
        segment("HTTP/1.1", ", data (noDecoder)"),
        segment("HTTP/1.", ", data (noDecoder)"),
        segment("HTTP/1.x 200 OK\r\n\r\n", ", data (noDecoder)"),
        segment("HTTP/2.0 200 OK\r\n\r\n", ", data (noDecoder)"),
        segment("http/1.1 200 OK\r\n\r\n", ", data (noDecoder)"),
        segment("GET / HTTP/2.0\r\n\r\n", ", data (noDecoder)"),
        segment("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n", ", data (noDecoder)"),
        segment("GET / HTTP/1.1 \r\n\r\n", ", data (noDecoder)"),
        segment("GET /HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
        segment("GET HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
        segment("GET\t/ HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
        segment("G(T / HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
        segment(" / HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
        segment("GET /\r\n\r\n", ", data (noDecoder)"),
        segment("\r\n\r\n", ", data (noDecoder)"),
        segment("\r\nGET / HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
        segment("{\"a\": \"GET / HTTP/1.1\r\n", ", data (noDecoder)"),
        segment("\u{16}\u{3}\u{1}", ", data (noDecoder)"),
        // The line's end is in a later segment. The method has to be one that is known.
        segment("GET /a/long/pa", ", http (cut short)"),
        segment("GET ", ", http (cut short)"),
        segment("GET", ", data (noDecoder)"),
        segment("GETS /a", ", data (noDecoder)"),
        segment("get /a", ", data (noDecoder)"),
        segment("M-SEARCH * HT", ", data (noDecoder)"),
        // Text that only looks like HTTP is taken for it.
        segment("HTTP/1.1 is a version", ", http (cut short)"),
        segment("HTTP/1.1 is a version\r\n", ", http (malformed startLine)"),
        segment("see RFC 9112 for HTTP/1.1\r\n", ", http (malformed startLine)"),
        segment("GET a dog", ", http (cut short)"),
        // The longest method there may be, and one letter more.
        segment(String(repeating: "A", count: 32) + " / HTTP/1.1\r\n\r\n", ", http"),
        segment(String(repeating: "A", count: 33) + " / HTTP/1.1\r\n\r\n", ", data (noDecoder)"),
    ]

    @Test(arguments: segments)
    func `a segment is HTTP when its first line says so`(_ test: Case) {
        let tree = decode(test.packet, .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test(arguments: ["GET", "HEAD", "POST", "PUT", "DELETE", "CONNECT", "OPTIONS", "TRACE", "PATCH"])
    func `each known method starts a message whose first line is not whole`(method: String) throws {
        let tree = decode(Packet.httpPacket(Array((method + " /a?b=c").utf8)), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http (cut short)")
        let http = try #require(tree.layer(.http))
        #expect(http.fields.map(\.name) == [.http(.method), .http(.separator), .undecoded])
        #expect(http.fields.map(\.value) == [.text(ObservedString(method)), .bytes, .hidden])
    }

    // MARK: Lines that are not whole

    /// The segment says nothing of its message's end, and the message does not until its headers are here, whether the
    /// capture has all of the segment or not.
    @Test func `a message whose headers are not all here may go on, and its segment knows what it misses`() {
        let whole = Packet.httpPacket(Self.request)
        for kept in [138, 137, 128] {
            let tree = decode(Array(whole.prefix(kept)), .ipv4, originalLength: whole.count)
            #expect(tree.summary == (kept == 138 ? "ipv4, tcp, http" : "ipv4, tcp, http (cut short)"))
            let missing = Observed.known(138 - kept)
            #expect(tree.path.map(\.missingBytes) == [missing, missing, kept == 138 ? missing : .unknown(.notReported)])
        }
        let segment = decode(Packet.httpPacket(Array(Self.request.dropLast())), .ipv4)
        #expect(segment.path.map(\.missingBytes) == [.known(0), .known(0), .unknown(.notReported)])
    }

    @Test func `a header that is not whole shows its name, once its colon is here`() throws {
        for (text, names) in [("Accep", 1), ("Accept", 1), ("Accept:", 2), ("Accept: text/pl", 2), ("Accept: a\r", 2)] {
            let message = Array(("GET / HTTP/1.1\r\nHost: a\r\n" + text).utf8)
            let tree = decode(Packet.httpPacket(message), .ipv4)
            #expect(tree.summary == "ipv4, tcp, http (cut short)")
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            let http = try #require(tree.layer(.http))
            #expect(http.everyPart(.http(.headerName)).count == names)
            #expect(http.everyPart(.http(.headerValue)).count == 1)
            #expect(http.fields.last?.name == .undecoded)
            #expect(http.fields.last?.value == .hidden)
        }
    }

    @Test(arguments: [(4096, false), (4097, true), (40000, true)])
    func `a long value is cut to the text that is kept and marked, and its field is all of it`(
        length: Int,
        isCut: Bool
    ) throws {
        let message = Packet.http("GET / HTTP/1.1", "X: " + String(repeating: "a", count: length))
        let tree = decode(Packet.httpPacket(message), .ipv4)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        let value = try #require(tree.layer(.http)?.field(.http(.headerValue)))
        #expect(value.range == 59 ..< 59 + length)
        guard case let .text(text) = value.value else {
            Issue.record("the value is not text")
            return
        }
        #expect(text.untrusted.utf8.count == 4096)
        #expect(text.isTruncated == isCut)
    }

    // MARK: Faults

    static func faulty(_ text: String, _ reason: String = "") -> Case {
        segment(text, ", http" + (reason.isEmpty ? "" : " (malformed \(reason))"))
    }

    static let faults: [Case] = [
        faulty("GET  HTTP/1.1\r\n\r\n", "startLine"),
        faulty("GET /a b HTTP/1.1\r\n\r\n", "startLine"),
        faulty("GET /a\tb HTTP/1.1\r\n\r\n", "startLine"),
        faulty("GET /a\rb HTTP/1.1\r\n\r\n", "startLine"),
        faulty("GET /a\u{1F}b HTTP/1.1\r\n\r\n", "startLine"),
        faulty("GET /a\u{7F}b HTTP/1.1\r\n\r\n", "startLine"),
        faulty("GET /a!~\u{E9} HTTP/1.1\r\n\r\n"),
        faulty("HTTP/1.1 200\r\n\r\n"),
        faulty("HTTP/1.1 200 \r\n\r\n"),
        faulty("HTTP/1.1 200 A\tb \u{E9}\r\n\r\n"),
        faulty("HTTP/1.1 \r\n\r\n", "startLine"),
        faulty("HTTP/1.1 20\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 20 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 2000 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 x00 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 2x0 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 20x OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1  200 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 /00 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 :00 OK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 200\tOK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 200 O\rK\r\n\r\n", "startLine"),
        faulty("HTTP/1.1 200 O\0K\r\n\r\n", "startLine"),
    ] + [
        ("Host: a", ""), ("Host:", ""), ("Host:a\u{1}b", ""), ("!#$%&'*+-.^_`|~09azAZ: a", ""),
        ("Host : a", "headerLine"), (" Host: a", "headerLine"), ("\tHost: a", "headerLine"), (": a", "headerLine"),
        ("Host", "headerLine"), ("Ho(st: a", "headerLine"), ("Host\u{E9}: a", "headerLine"),
        ("Host: a\rb", "headerLine"), ("Host: a\r", "headerLine"), ("Host: a\0b", "headerLine"),
        ("Host: a\r\n b\rc", "headerLine"), ("Host: a\r\nb", "headerLine"),
    ].map { faulty("GET / HTTP/1.1\r\n\($0)\r\n\r\n", $1) }

    @Test(arguments: faults)
    func `a message is held to its lines' form`(_ test: Case) {
        let tree = decode(test.packet, .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
    }

    @Test func `a malformed line leaves the lines before it, and hides the bytes left`() throws {
        let message = Packet.http("HTTP/1.1 200 OK", "Server: a", "Cookie : a=made-up", "Date: b")
        let http = try #require(decode(Packet.httpPacket(message), .ipv4).layer(.http))
        #expect(http.condition == .malformed(.headerLine))
        #expect(http.everyPart(.http(.headerName)).map(\.value) == [.text(ObservedString("Server"))])
        #expect(http.fields.last?.name == .undecoded)
        #expect(http.fields.last?.value == .hidden)
        #expect(http.fields.last?.range == 68 ..< 99)
    }
}
