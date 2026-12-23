// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// What is hidden of an address, wherever in an HTTP message it stands: a query, a fragment, a user name, and the value
/// of a parameter whose name says that it may be a credential. The secrets here are made up.
@Suite("Layers: HTTP addresses")
struct HTTPAddressTests {
    typealias Value = (String, [String])

    static let values: [Value] = [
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
        ("https://made;token=up@example.com", ["https://", "userInformation 25"]),
        // A query or a fragment ends the place of a user name.
        ("//a?b@c", ["//a", "query 4"]),
        ("//a#b@c", ["//a", "query 4"]),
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
    func `a value is shown up to a query, a fragment or a user name in it`(value: Value) throws {
        try Self.expect(value)
    }

    private static func expect(_ value: Value) throws {
        let header = try HTTPSecretsTests.header("Referer: " + value.0)
        #expect(HTTPSecretsTests.parts(header.parts) == value.1)
    }

    // MARK: Parameters

    static let parameters: [Value] = [
        // In any segment of a path, among others, and in letters of either case.
        ("http://example.com/a;jsessionid=made-up", ["http://example.com/a;jsessionid=", "parameterValue 7"]),
        ("/a;jsessionid=made-up/b", ["/a;jsessionid=", "parameterValue 9"]),
        ("/a;b=c/d/e;f=g;Token=made-up;h=i/j", ["/a;b=c/d/e;f=g;Token=", "parameterValue 13"]),
        ("/;JSESSIONID=made-up", ["/;JSESSIONID=", "parameterValue 7"]),
        ("/a;sId=made-up", ["/a;sId=", "parameterValue 7"]),
        // Without a semicolon, and with another sign before the name.
        ("/a/session=made-up", ["/a/session=", "parameterValue 7"]),
        ("token=made-up", ["token=", "parameterValue 7"]),
        ("a=b&token=made-up", ["a=b&token=", "parameterValue 7"]),
        ("a=b, token=made-up", ["a=b, token=", "parameterValue 7"]),
        ("a=token=made-up", ["a=token=", "parameterValue 7"]),
        ("a; token = made-up", ["a; token =", "parameterValue 8"]),
        ("a; token\t=\"made-up\"", ["a; token\t=", "parameterValue 9"]),
        ("a; token \t =made-up", ["a; token \t =", "parameterValue 7"]),
        // The first of two, also where a user name could stand before them.
        ("//a;token=made-up;key=b", ["//a;token=", "parameterValue 13"]),
        ("\"token\"=made-up", ["\"token\"=", "parameterValue 7"]),
        ("token==", ["token=", "parameterValue 1"]),
        ("//example.com;token=made-up/a", ["//example.com;token=", "parameterValue 9"]),
        ("/a;\(String(repeating: "b", count: 65))=made-up", [
            "/a;\(String(repeating: "b", count: 65))=", "parameterValue 7",
        ]),
        // A name that says nothing, a name without a value, and a word that belongs to another name.
        ("/a;\(String(repeating: "b", count: 64))=c", ["/a;\(String(repeating: "b", count: 64))=c"]),
        ("a=\(String(repeating: "b", count: 64))=c", ["a=\(String(repeating: "b", count: 64))=c"]),
        ("/a;b=c", ["/a;b=c"]),
        ("/a;token", ["/a;token"]),
        ("/a;token=", ["/a;token="]),
        ("/token/b=c", ["/token/b=c"]),
        ("token;b=c", ["token;b=c"]),
        ("token,b=c", ["token,b=c"]),
        ("token&b=c", ["token&b=c"]),
        ("a=token b=c", ["a=token b=c"]),
        ("token \t b =c", ["token \t b =c"]),
        ("/a;design=b;spin=c", ["/a;design=b;spin=c"]),
    ]

    @Test(arguments: parameters)
    func `the value of a parameter is hidden when its name says that it may be a credential`(value: Value) throws {
        try Self.expect(value)
    }

    @Test(arguments: [
        "text/html;charset=utf-8", "multipart/form-data; boundary=a", "max-age=0, no-cache", "W/\"abc==\"",
        "for=192.0.2.1;proto=https", "timeout=5, max=100", "text/html,application/json;q=0.9,*/*;q=0.8",
        "bytes 0-9/10", "h3=\":443\"; ma=86400", "Example/1.0 (+https://example.com/bot)",
    ])
    func `an ordinary value with parameters is shown`(value: String) throws {
        try Self.expect((value, [value]))
    }

    // MARK: Escapes

    static let escapes: [Value] = [
        ("/a%3Bjsessionid%3Dmade-up", ["/a%3Bjsessionid%3D", "parameterValue 7"]),
        ("/a%3bjsessionid%3dmade-up", ["/a%3bjsessionid%3d", "parameterValue 7"]),
        ("/a;%73ession=made-up", ["/a;%73ession=", "parameterValue 7"]),
        ("/a;%74%4F%6b%65%6E=made-up", ["/a;%74%4F%6b%65%6E=", "parameterValue 7"]),
        ("/a;token%20=made-up", ["/a;token%20=", "parameterValue 7"]),
        // Neither white space nor a control character, in a name or after it, keeps it from being known.
        ("/a;to%0Aken=made-up", ["/a;to%0Aken=", "parameterValue 7"]),
        ("/a;to%01ken=made-up", ["/a;to%01ken=", "parameterValue 7"]),
        ("/a;token%20%0A=made-up", ["/a;token%20%0A=", "parameterValue 7"]),
        ("/a;token%0D%0A%09%00%7F%20=made-up", ["/a;token%0D%0A%09%00%7F%20=", "parameterValue 7"]),
        ("/a;token%20%0Ab=c", ["/a;token%20%0Ab=c"]),
        ("/a%2Ftoken%2Fb=c", ["/a%2Ftoken%2Fb=c"]),
        ("/a%3Fb%3Dmade-up", ["/a", "query 14"]),
        ("/a%23made-up", ["/a", "query 10"]),
        // An address in another, and one in that.
        ("/go/http%3A%2F%2Fexample.com%2Fa%3Fb%3Dmade-up", ["/go/http%3A%2F%2Fexample.com%2Fa", "query 14"]),
        ("/go/http%3A%2F%2Fmade%3Aup%40example.com", ["/go/http%3A%2F%2F", "userInformation 23"]),
        ("/a%253Bsession%253Dmade-up", ["/a%253Bsession%253D", "parameterValue 7"]),
        ("/a%2525253Bs%252565ssion%25253Dmade-up", ["/a%2525253Bs%252565ssion%25253D", "parameterValue 7"]),
        ("/a%252Fb%253Fmade-up", ["/a%252Fb", "query 12"]),
        // A password has its own signs written so, and none of them ends it.
        ("https://made:u%2Fp@example.com/a", ["https://", "userInformation 24"]),
        ("https://made:u%3Fp@example.com/a", ["https://", "userInformation 24"]),
        ("https://made:%23%20%22%3C%3E%09@example.com", ["https://", "userInformation 35"]),
        ("https://a%2F%2Fb@example.com", ["https://", "userInformation 20"]),
        // But where there is no user name, they are what they stand for.
        ("https://a%3Fmade-up/b", ["https://a", "query 12"]),
        ("https://a%2Ftoken%3Dmade-up/b", ["https://a%2Ftoken%3D", "parameterValue 9"]),
        // Not escapes.
        ("/a%", ["/a%"]),
        ("/a%3", ["/a%3"]),
        ("/a%3G%G3", ["/a%3G%G3"]),
        ("/a%%3Fb", ["/a%", "query 4"]),
        ("/a%25", ["/a%25"]),
        ("/a%2525x", ["/a%2525x"]),
        ("/a%%25%253", ["/a%%25%253"]),
    ]

    @Test(arguments: escapes)
    func `a character is the same when it is written as an escape, however often`(value: Value) throws {
        try Self.expect(value)
    }

    // MARK: Targets

    static let targets: [Value] = [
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
        ("/a;jsessionid=made-up/b", ["/a;jsessionid=", "parameterValue 9"]),
        ("/a;b=c", ["/a;b=c"]),
    ]

    @Test(arguments: targets)
    func `a request's target is shown up to what may be a credential`(target: Value) throws {
        let tree = decode(Packet.httpPacket(Packet.http("GET \(target.0) HTTP/1.1")), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        #expect(try HTTPSecretsTests.parts(#require(tree.layer(.http)).fields) == target.1)
    }

    @Test(arguments: [
        ("See /a?b=made-up", ["See /a", "query 10"]),
        ("See http://made:up@example.com", ["See http://", "userInformation 19"]),
        ("See /a;session=made-up", ["See /a;session=", "parameterValue 7"]),
        ("?", ["query 1"]),
        ("Ask a@example.com", ["Ask a@example.com"]),
        ("a@example.com", ["a@example.com"]),
    ] as [Value])
    func `a response's reason is shown up to what may be a credential`(reason: Value) throws {
        let tree = decode(Packet.httpPacket(Packet.http("HTTP/1.1 302 " + reason.0)), .ipv4)
        #expect(tree.summary == "ipv4, tcp, http")
        #expect(LayerTreeCheck.problems(of: tree).isEmpty)
        #expect(try HTTPSecretsTests.parts(#require(tree.layer(.http)).fields) == reason.1)
    }

    @Test func `a host is an address without its two slashes`() throws {
        for name in ["Host", "hOST", "X-Forwarded-Host"] {
            let host = try HTTPSecretsTests.header(name + ": example.com:8080")
            #expect(HTTPSecretsTests.parts(host.parts) == ["example.com:8080"])
            let named = try HTTPSecretsTests.header(name + ": made:up@example.com")
            #expect(HTTPSecretsTests.parts(named.parts) == ["userInformation 19"])
        }
        let other = try HTTPSecretsTests.header("Hosts: a@example.com")
        #expect(HTTPSecretsTests.parts(other.parts) == ["a@example.com"])
    }

    // MARK: Every place

    /// Addresses with something made up in each part that may be a credential: with and without a host, with escapes,
    /// and one in another.
    static let secret = [
        "http://example.com/a;jsessionid=made-up", "/a;b=c/d;Token=made-up/e;f=g", "/a;SESSION=made-up",
        "/a%3Bsession%3Dmade-up", "/a;%73ession=made-up", "http://example.com/a?b=made-up", "/a?made-up", "/a#made-up",
        "http://made-up@example.com/a", "http://a:made-up@example.com/a", "//a:%2Fmade-up@example.com",
        "/go/http%3A%2F%2Fexample.com%2Fa%3Fb%3Dmade-up", "/go/http%253A%252F%252Fa%253Amade-up%2540example.com",
        "/go/http%3A%2F%2Fexample.com%2Fa%3Bsession%3Dmade-up",
    ]

    /// The headers whose value is an address or may have one in it, each with an example of how it has it. The address
    /// takes the place of the asterisk.
    static let places = [
        "Location: *", "Content-Location: *", "Referer: *", "Origin: *", "Host: *", "Destination: *", "SourceMap: *",
        "Access-Control-Allow-Origin: *", "Service-Worker-Allowed: *", "X-Forwarded-Host: *", "X-Original-URL: *",
        "X-Accel-Redirect: *", "Ping-To: *", "Server: *", "X-Anything: *",
        "Link: </a>; rel=\"prev\", <*>; rel=\"next\"",
        "Refresh: 5; url=*",
        "Refresh: 5;URL='*'",
        "Alt-Svc: h3=\"*\"; ma=5",
        "Forwarded: for=192.0.2.1;host=\"*\"",
        "Via: 1.1 example (*)",
        "User-Agent: Example/1.0 (+*)",
        "Content-Security-Policy: default-src 'self'; report-uri *",
        "Report-To: {\"endpoints\":[{\"url\":\"*\"}]}",
        "Reporting-Endpoints: main=\"*\"",
        "X-Frame-Options: ALLOW-FROM *",
        "From: a@example.com, *",
        "Location:\r\n *",
    ]

    @Test(arguments: secret)
    func `an address shows no credential, whichever header it is in`(address: String) throws {
        for place in Self.places {
            let line = place.replacing("*", with: address)
            let tree = decode(Packet.httpPacket(Packet.http("HTTP/1.1 302 Found", line)), .ipv4)
            #expect(tree.summary == "ipv4, tcp, http")
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            #expect(!tree.showsText("made-up"), "\(place)")
            // The value is shown up to the secret, and the rest of it is one field.
            let header = try #require(tree.layer(.http)?.field(.http(.header)))
            let parts = HTTPSecretsTests.parts(header.parts)
            let isAtStart = parts.first?.hasPrefix("userInformation") == true
            #expect(parts.count == (isAtStart ? 1 : 2), "\(place)")
            #expect(isAtStart || line.contains(parts[0]), "\(place)")
        }
    }

    @Test(arguments: secret)
    func `an address shows no credential in a request's target or a response's reason`(address: String) {
        for line in ["GET \(address) HTTP/1.1", "HTTP/1.1 302 \(address)", "HTTP/1.1 302 See (\(address))"] {
            let tree = decode(Packet.httpPacket(Packet.http(line)), .ipv4)
            #expect(tree.summary == "ipv4, tcp, http")
            #expect(LayerTreeCheck.problems(of: tree).isEmpty)
            #expect(!tree.showsText("made-up"), "\(line.prefix(4))")
        }
    }
}

extension LayerTree {
    /// Whether a text is in any field that shows one, or in what the tree says of itself.
    func showsText(_ text: String) -> Bool {
        let isInField = everyLeaf.contains { leaf in
            guard case let .text(shown) = leaf.value else { return false }
            return shown.untrusted.contains(text)
        }
        return isInField || outline.contains(text)
    }
}
