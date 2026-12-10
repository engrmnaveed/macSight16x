// SPDX-License-Identifier: Apache-2.0

import SightNet

/// Valid messages built in code, for the boundary tests and as the material the random tests change.
enum NameSourceCorpus {
    private typealias Message = DNSMessageBuilder
    private typealias Record = DNSMessageBuilder.Record

    /// DNS answers with their layouts: plain, through CNAME links, compressed, with both families, and truncated.
    static let dns: [(name: String, layout: DNSMessageBuilder.Layout)] = {
        let first = InternetAddress.ipv4(192, 0, 2, 10)
        let second = InternetAddress.ipv4(198, 51, 100, 20)
        let sixth = InternetAddress.ipv6(high: 0x2001_0DB8_0000_0000, low: 6)
        var truncated = Message(asking: "api.example.com", [.address("api.example.com", first)])
        truncated.isTruncated = true
        var other = Record.address("api.example.com", second)
        other.recordClass = 3
        var withTrailing = Message(asking: "api.example.com", [.address("api.example.com", first)])
        withTrailing.trailing = [0, 0, 6, 0, 1] + [UInt8](repeating: 0x41, count: 12)
        let messages: [(String, Message)] = [
            ("plain", Message(asking: "api.example.com", [.address("api.example.com", first)])),
            ("links", Message(asking: "www.example.com", [
                .alias("www.example.com", to: "edge.example.net"),
                .alias("edge.example.net", to: "node.cdn.example"),
                .address("node.cdn.example", first),
                .address("node.cdn.example", sixth),
            ])),
            ("compressed", Message(asking: "api.example.com", [
                .alias(.pointer(12), to: .text("edge", then: 16)),
                .address(.text("edge", then: 16), first),
                .address(.text("edge", then: 16), sixth),
            ])),
            ("skipped", Message(asking: "api.example.com", [
                .text("api.example.com", Array("v=example".utf8)),
                other,
                .address("other.example", second),
                .address("api.example.com", first),
            ])),
            ("truncated", truncated),
            ("empty", Message(asking: "api.example.com", [])),
            ("trailing", withTrailing),
        ]
        return messages.map { ($0.0, $0.1.layout()) }
    }()

    /// ClientHellos: plain, browser-like, old, and one with odd but valid fields.
    static let hellos: [(name: String, hello: ClientHelloBuilder)] = {
        var old = ClientHelloBuilder()
        old.extensions = nil
        old.legacyVersion = 0x0301
        var odd = ClientHelloBuilder(extensions: [
            .serverName("WWW.Example.COM."),
            .protocolList([[0x0A, 0x0A], Array("h2".utf8), Array("spdy/3".utf8)]),
            .other(0xAAAA, []),
            .versions([0x0A0A, 0x0303]),
        ])
        odd.sessionID = []
        return [
            ("plain", ClientHelloBuilder()),
            ("browser-like", ClientHelloBuilder.browserLike()),
            ("old", old),
            ("odd", odd),
        ]
    }()

    /// The hellos in records, each in one record and some split over several.
    static let tls: [(name: String, writer: ByteWriter)] = hellos.map { ($0.name, $0.hello.records()) } + [
        ("split", ClientHelloBuilder().records(fragments: [7, 30])),
        ("one-byte records", hellos[3].hello.records(fragments: [Int](repeating: 1, count: 40))),
    ]
}
