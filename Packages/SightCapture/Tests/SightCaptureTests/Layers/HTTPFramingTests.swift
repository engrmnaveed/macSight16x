// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import SightCore
import Testing

/// Where an HTTP message ends, and what is read of the bytes after it in its segment: more messages, or none.
@Suite("Layers: HTTP messages in one segment")
struct HTTPFramingTests {
    /// An answer that has no content and says that another comes, and that other, whose header is a credential.
    static let continued = Packet.http("HTTP/1.1 100 Continue") + Packet.http("HTTP/1.1 200 OK", "Set-Cookie: made-up")

    @Test func `a message after another is read as one, and its credential is hidden`() {
        let tree = decode(Packet.httpPacket(Self.continued), .ipv4)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        let tcp = tree.outline(.tcp).split(separator: "\n").drop { !$0.contains("http") }
        #expect(tcp.joined(separator: "\n") == """
          http 40..<65
            - version 40..<48 = "HTTP/1.1"
            - separator 48..<49 = bytes
            - statusCode 49..<52 = "100"
            - separator 52..<53 = bytes
            - reason 53..<61 = "Continue"
            - lineEnd 61..<63 = bytes
            - headersEnd 63..<65 = bytes
          http 65..<105, may go on
            - version 65..<73 = "HTTP/1.1"
            - separator 73..<74 = bytes
            - statusCode 74..<77 = "200"
            - separator 77..<78 = bytes
            - reason 78..<80 = "OK"
            - lineEnd 80..<82 = bytes
            - header 82..<103
              - headerName 82..<92 = "Set-Cookie"
              - separator 92..<94 = bytes
              - headerValue 94..<101 = hidden
              - lineEnd 101..<103 = bytes
            - headersEnd 103..<105 = bytes
        """)
    }

    /// Messages, and the layers in their segment.
    static func segment(_ text: String, _ layers: String) -> PacketCase {
        PacketCase(text.debugDescription, Packet.httpPacket(Array(text.utf8)), "ipv4, tcp, " + layers)
    }

    static let get = "GET / HTTP/1.1\r\n\r\n"

    static let segments = [
        // A message that has no content ends at its empty line, and another may follow.
        segment(get + get, "http, http"),
        segment(get + "HTTP/1.1 200 OK\r\n\r\n", "http, http"),
        segment("HTTP/1.1 199 A\r\nContent-Length: 5\r\n\r\n" + get, "http, http"),
        segment("HTTP/1.1 204 No Content\r\n\r\n" + get, "http, http"),
        segment("HTTP/1.1 304 Not Modified\r\nContent-Length: 5\r\n\r\n" + get, "http, http"),
        segment("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n" + get, "http, http"),
        segment(get + "GET /a?b", "http, http (cut short)"),
        segment(get + "GET / HTTP/1.1\r\nA : b\r\n\r\n", "http, http (malformed headerLine)"),
        // Or bytes that start none.
        segment(get + "\r\n", "http, data (noDecoder)"),
        segment(get + "a", "http, data (noDecoder)"),
        segment("HTTP/1.1 101 Switching Protocols\r\n\r\n\u{1}\u{5}hello", "http, data (noDecoder)"),
        segment("HTTP/1.1 204 No Content\r\n\r\n(a) " + get, "http, data (noDecoder)"),
        segment("HTTP/1.1 304 Not Modified\r\nContent-Length: 4\r\n\r\ngone", "http, data (noDecoder)"),
        // One whose headers give its content's length ends after it.
        segment("POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\ngone", "http, data (messageBody)"),
        segment("POST / HTTP/1.1\r\nContent-Length: 4\r\n\r\ngone" + get, "http, data (messageBody), http"),
        segment("HTTP/1.1 302 Found\r\nContent-Length: 4\r\n\r\ngone", "http, data (messageBody)"),
        segment("HTTP/1.1 200 OK\r\ncontent-LENGTH:\t4 \r\n\r\ngone" + get, "http, data (messageBody), http"),
        segment("HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\ngone\r\n", "http, data (messageBody), data (noDecoder)"),
        segment("HTTP/1.1 200 OK\r\nContent-Length: 04\r\nContent-Length: 4\r\n\r\ngone" + get, """
        http, data (messageBody), http
        """),
        // Not all of the content is here.
        segment("POST / HTTP/1.1\r\nContent-Length: 5\r\n\r\ngone", "http, data (messageBody)"),
        segment("POST / HTTP/1.1\r\nContent-Length: 999999999999999\r\n\r\ngone", "http, data (messageBody)"),
        segment("POST / HTTP/1.1\r\nContent-Length: 5\r\n\r\n", "http"),
        // What starts a message is read as one where content should be: an answer to `HEAD` has none.
        segment("HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nHTTP/1.1 200 OK\r\n\r\n", "http, http"),
        segment("HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\n" + get, "http, http"),
        segment("HTTP/1.1 200 OK\r\n\r\n" + get, "http, http"),
        segment("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n" + get, "http, http"),
        // The start of a line is not enough there, nor is a method that is not known. Elsewhere either is.
        segment("HTTP/1.1 200 OK\r\nContent-Length: 18\r\n\r\nSEE / HTTP/1.1\r\n\r\n", "http, data (messageBody)"),
        segment("HTTP/1.1 200 OK\r\n\r\nSEE / HTTP/1.1\r\n\r\n", "http, data (messageRest)"),
        segment(get + "SEE / HTTP/1.1\r\n\r\n", "http, http"),
        segment("HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nGET a dog", "http, data (messageBody)"),
        segment("HTTP/1.1 200 OK\r\n\r\nGET a dog", "http, data (messageRest)"),
        segment("HTTP/1.1 200 OK\r\n\r\nGET a dog\r\n", "http, data (messageRest)"),
        // Nothing that is read says where the content ends.
        segment("HTTP/1.1 200 OK\r\n\r\ngone", "http, data (messageRest)"),
        segment("HTTP/1.1 200 OK\r\n\r\n", "http"),
        segment("POST / HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n4\r\ngone\r\n0\r\n\r\n" + get, """
        http, data (messageRest)
        """),
        segment("POST / HTTP/1.1\r\ntransfer-encoding: a\r\nContent-Length: 4\r\n\r\ngone", "http, data (messageRest)"),
        segment("POST / HTTP/1.1\r\nContent-Length: 4\r\nTransfer-Encoding:\r\n\r\ngone", "http, data (messageRest)"),
        // One message more than are read.
        segment(String(repeating: get, count: 17), String(repeating: "http, ", count: 16) + "data (limit)"),
    ] + [
        "", "+4", "-4", "4a", "4 4", "4, 4", "0x4", "4.0", "\r\n 4", "4\r\n 4", "4\r\nContent-Length: 5",
        "a\r\nContent-Length: 4", "4\r\nContent-Length: a", "a\r\nContent-Length: 4\r\nContent-Length: 4",
        "1000000000000000", "99999999999999999999999",
    ].map { length in
        segment("POST / HTTP/1.1\r\nContent-Length: \(length)\r\n\r\ngone", "http, data (messageRest)")
    }

    @Test(arguments: segments)
    func `a message ends where its status or its headers say, and the next one is read`(_ test: PacketCase) {
        let tree = decode(test.packet, .ipv4)
        #expect(tree.summary == test.summary)
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        // Only the last of the messages may go on in the next segment.
        let messages = tree.everyLayer.filter { $0.kind == .http }
        #expect(messages.dropLast().allSatisfy { $0.missingBytes == .known(0) })
    }

    @Test func `a message knows that it is whole when it says where it ends and all of it is here`() throws {
        for (length, rest, missing) in [
            (4, "gone", Observed.known(0)), (3, "gone", .known(0)), (0, "", .known(0)),
            (5, "gone", .unknown(.notReported)), (4, "", .unknown(.notReported)),
        ] {
            let message = Packet.http("POST / HTTP/1.1", "Content-Length: \(length)", content: rest)
            let tree = decode(Packet.httpPacket(message), .ipv4)
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            let http = try #require(tree.layer(.http))
            #expect(http.missingBytes == missing, "\(length)")
            #expect(http.range.count == message.count - (length == 3 ? 1 : 0))
            #expect(http.carried.map(\.missingBytes) == (length == 0 || rest.isEmpty ? [] : [missing]))
        }
    }

    // MARK: Limits

    @Test func `up to 16 messages are read in a packet, and the rest is bytes`() {
        for (count, rest) in [(16, []), (17, ["data (limit)"]), (1000, ["data (limit)"])] {
            let message = [[UInt8]](repeating: Array(Self.get.utf8), count: count).flatMap(\.self)
            let tree = decode(Packet.httpPacket(message), .ipv4)
            let layers = ["ipv4", "tcp"] + [String](repeating: "http", count: 16) + rest
            #expect(tree.summary == layers.joined(separator: ", "))
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }

    @Test func `the messages of a packet share the 128 lines of headers`() {
        let message = HostileMessages.headers(100, "A: b")
        let tree = decode(Packet.httpPacket(message + message + message + Array(Self.get.utf8)), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http, http, http, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        let messages = tree.everyLayer.filter { $0.kind == .http }
        #expect(messages.map { $0.everyPart(.http(.header)).count } == [100, 28, 0, 0])
        let unread = messages.map { $0.field(.http(.headersNotRead)) }
        #expect(unread.map { $0?.range.count } == [nil, 72 * 6, 100 * 6, nil])
        #expect(unread.compactMap(\.self).allSatisfy { $0.value == .hidden })
    }

    /// The length may be in one of the headers that are not read, so none is taken to be right.
    @Test func `a message with headers that are not read does not say where it ends`() {
        let headers = String(repeating: "A: b\r\n", count: 127) + "Content-Length: 1\r\n"
        for (more, rest) in [("", "messageBody), data (noDecoder)"), ("A: b\r\n", "messageRest)")] {
            let message = Array(("POST / HTTP/1.1\r\n" + headers + more + "\r\ngone").utf8)
            let tree = decode(Packet.httpPacket(message), .ipv4)
            #expect(tree.summary == "ipv4, tcp, http, data (" + rest)
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        }
    }
}
