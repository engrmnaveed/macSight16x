// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// A destination made from what the knowledge base recognized (`Destination.init(recognized:host:claim:)`): the
/// service and its validated name, through a host name tied to the address and covered by the match.
struct DestinationRecognizedTests {
    static func bound(_ text: String) throws -> Destination.BoundName {
        try Destination.BoundName(host: KnowledgeFixture.host(text), source: .flow)
    }

    @Test func `a match through the service's own domain reads as the service, with its host`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let host = try Self.bound("api.code.example")
        let destination = try Destination(recognized: match, host: host)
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
        let destination = try Destination(recognized: match, host: Self.bound("code.example"))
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
            try Destination(recognized: match, host: bound)
        }
    }

    /// A shared domain says who serves the host, not whose content it is (destinations.md §6.4): the destination reads
    /// as the host, with no category and no owner, so it is never stated as the service.
    @Test func `a match through a shared domain reads as the host`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("acme.pages.code-host.example", in: base))
        #expect(match.isShared)
        let host = try Self.bound("acme.pages.code-host.example")
        let destination = try Destination(recognized: match, host: host)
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
        #expect(try Destination(recognized: match, host: host).naming == .host(host))
    }

    @Test func `a claim the program made is carried beside the service`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let claim = try Destination.ClaimedName(
            host: KnowledgeFixture.host("other.example"),
            source: .tlsClientHello,
            mayBeCover: false
        )
        let destination = try Destination(recognized: match, host: Self.bound("api.code.example"), claim: claim)
        #expect(destination.claim == claim)
    }

    @Test func `a sentence names a recognized destination by its service`() throws {
        let base = try KnowledgeFixture.read()
        let match = try #require(try KnowledgeFixture.match("api.code.example", in: base))
        let destination = try Destination(recognized: match, host: Self.bound("api.code.example"))
        let record = try ConnectionActivity(
            id: ConnectionID(),
            subject: Subjects.observed("Zed"),
            tool: .subjectItself,
            destination: destination,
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
            context: CopyGuideTimelineTests.context
        )
        #expect(lines.map(\.sentence.text) == [
            "Zed made a connection to Example Code Host. Nothing was sent or received.",
        ])
    }
}
