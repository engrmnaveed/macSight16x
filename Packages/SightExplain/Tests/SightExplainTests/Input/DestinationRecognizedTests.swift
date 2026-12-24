// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A destination made from what the knowledge base recognized (`Destination.init(recognized:host:in:claim:)`): the
/// service and its validated name, through a host name tied to the address and covered by the match.
struct DestinationRecognizedTests {
    static func bound(_ text: String) throws -> Destination.BoundName {
        try Destination.BoundName(host: KnowledgeFixture.host(text), source: .flow)
    }

    @Test func `a match through the service's own domain reads as the service, with its host`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let host = try Self.bound("api.code.example")
        let destination = try Destination(recognized: match, host: host, in: base)
        guard case let .service(key, name, shown) = destination.naming else {
            Issue.record("not a service")
            return
        }
        #expect(try key == ServiceKey("example-code-host"))
        #expect(name == ServiceName(service: match.service))
        #expect(shown == .known(host))
        #expect(try destination.category == CategoryKey("code-hosting"))
        #expect(destination.ownerKnown)
        #expect(destination.claim == nil)
    }

    @Test func `the domain itself is covered by its match`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("code.example", in: base))
        let destination = try Destination(recognized: match, host: Self.bound("code.example"), in: base)
        guard case .service = destination.naming else {
            Issue.record("not a service")
            return
        }
    }

    /// A match goes with the host it was looked up for. Paired with another host, it would name a service the host
    /// is not.
    @Test(arguments: ["other.example", "xcode.example", "code.example.test", "example"])
    func `a host the match does not cover is refused`(_ text: String) throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        guard let host = HostName(ObservedString(text)) else {
            // A name of one label is not a host name, so it can never be paired with a match.
            #expect(text == "example")
            return
        }
        let bound = try Destination.BoundName(host: host, source: .flow)
        #expect(throws: InputRefusal.hostNotInMatch) {
            try Destination(recognized: match, host: bound, in: base)
        }
    }

    /// A host under the match's domain can still be another service's: here a shared domain of one service sits
    /// under the domain of another. The knowledge base gives the host to the inner service, so the outer service's
    /// match is refused for it, and the outer service is never stated as where the connection went.
    @Test func `a host the knowledge base gives to another service is refused, though it is under the match`() throws {
        let base = try NestedFixture.read()
        let outer = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        #expect(outer.service.key.rawValue == "example-code-host")
        let inner = try #require(try KnowledgeFixture.match("acme.pages.code.example", in: base))
        #expect(inner.service.key.rawValue == "example-pages-host")
        #expect(inner.isShared)

        let host = try Self.bound("acme.pages.code.example")
        #expect(host.host.isWithin(outer.matchedDomain))
        #expect(throws: InputRefusal.hostNotInMatch) {
            try Destination(recognized: outer, host: host, in: base)
        }
        #expect(try Destination(recognized: inner, host: host, in: base).naming == .host(host))
    }

    /// A shared match paired with a host it was not looked up for is refused before its being shared is read, so the
    /// host is never stated through a match that is not its own.
    @Test(arguments: ["other.example", "code.example", "api.code.example"])
    func `a shared match with a host it was not looked up for is refused`(_ text: String) throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("acme.pages.code-host.example", in: base))
        #expect(match.isShared)
        let host = try Self.bound(text)
        #expect(throws: InputRefusal.hostNotInMatch) {
            try Destination(recognized: match, host: host, in: base)
        }
    }

    /// A shared domain says who serves the host, not whose content it is (destinations.md §6.4): the destination reads
    /// as the host, with no category and no owner, so it is never stated as the service.
    @Test func `a match through a shared domain reads as the host`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("acme.pages.code-host.example", in: base))
        #expect(match.isShared)
        let host = try Self.bound("acme.pages.code-host.example")
        let destination = try Destination(recognized: match, host: host, in: base)
        #expect(destination.naming == .host(host))
        #expect(destination.category == nil)
        #expect(!destination.ownerKnown)
    }

    /// With a public suffix list that could not be read, every match is shared (destinations.md §6.5), so no service
    /// is stated as where a connection went.
    @Test func `with a suffix list not read, every match reads as its host`() throws {
        let base = try KnowledgeFixture.read(suffixes: .notRead)
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let host = try Self.bound("api.code.example")
        #expect(try Destination(recognized: match, host: host, in: base).naming == .host(host))
    }

    @Test func `a claim the program made is carried beside the service`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let claim = try Destination.ClaimedName(
            host: KnowledgeFixture.host("other.example"),
            source: .tlsClientHello,
            mayBeCover: false
        )
        let host = try Self.bound("api.code.example")
        let destination = try Destination(recognized: match, host: host, in: base, claim: claim)
        #expect(destination.claim == claim)
    }

    @Test func `a sentence names a recognized destination by its service`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let destination = try Destination(recognized: match, host: Self.bound("api.code.example"), in: base)
        let record = try ConnectionActivity(
            id: ConnectionID(),
            subject: Subjects.observed("Zed"),
            tool: .subjectItself,
            destination: destination,
            remote: Flow.remote(of: destination),
            direction: .known(.outbound),
            bytes: .known(ByteCounts(sent: 0, received: 0)),
            firstSeen: SampleTime.at(9, 0),
            firstSeenIsStart: true,
            lastSeen: SampleTime.at(9, 0, 1),
            end: ConnectionEnd(time: SampleTime.at(9, 0, 1), isExact: true),
            firstContact: ConnectionActivity.FirstContact(forActor: .known(false), forMac: .known(false)),
            verdict: nil,
            reason: nil,
            hold: nil,
            coverage: ConnectionActivityTests.exactCoverage,
            interval: nil
        )
        let watermark = SampleTime.watermark(SampleTime.at(9, 5))
        let bursts = BurstGrouper.group([.connection(record), .watermark(watermark)])
        let lines = ConnectionTimeline.lines(
            of: bursts,
            at: watermark,
            depth: .glance,
            context: CopyGuideTimelineTests.context,
            verb: .talking
        )
        #expect(lines.map(\.sentence.text) == [
            "Zed made a connection to Example Code Host. Nothing was sent or received.",
        ])
    }
}

/// A knowledge base file with one service's shared domain under another service's domain, which the reader accepts:
/// the index refuses a domain nested under another only within one service. The names are made up, under the names
/// reserved for examples (hard rule 8).
enum NestedFixture {
    static let file = """
    {"schema":1,"kind":"destinations","sequence":1,"updated":"2026-12-16","services":[
    {"key":"example-code-host","name":"Example Code Host","owner":"Example Owner","category":"code-hosting",
    "description":"Hosts source code for the examples.","domains":["code.example"],
    "sharedDomains":[],"sources":["https://code.example/docs/network"]},
    {"key":"example-pages-host","name":"Example Pages Host","owner":"Example Pages Owner","category":"code-hosting",
    "description":"Serves pages its customers publish.","domains":["b-pages.example"],
    "sharedDomains":["pages.code.example"],"sources":["https://b-pages.example/docs/network"]}]}
    """

    static func read() throws -> DestinationKnowledgeBase {
        try DestinationKnowledgeBase(decoding: Array(file.utf8), suffixes: Suffixes.bundled)
    }
}
