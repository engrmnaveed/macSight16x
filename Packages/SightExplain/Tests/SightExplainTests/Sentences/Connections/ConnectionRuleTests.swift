// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// Rules of the connection sentences that breaking once, in an independent review, showed no test held (the lead's
/// ruling R12 on M2-10): each is pinned here, so that breaking it again fails a test.
struct ConnectionRuleTests {
    static let watermark = SampleTime.watermark(SampleTime.now)

    static func agent() throws -> Subject {
        try Subjects.registered("Claude Code")
    }

    /// A first contact Sight does not know is never said to be one: only a known first contact reads "New:".
    @Test(arguments: [UnknownReason.notReported, .notCovered])
    func `a first contact Sight does not know is never worded as new`(_ reason: UnknownReason) throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            bytes: .unknown(.notReported),
            firstContact: .unknown(reason)
        )
        #expect(Words.text(burst) == "Claude Code talked to GitHub.")
        #expect(Words.text(burst, .detail) == "Talked to GitHub")
        let lines = ConnectionTimeline.lines(of: [burst], at: Self.watermark, depth: .glance, context: Words.context)
        #expect(lines.map(\.notice) == [nil])
    }

    /// A name only the program gave follows a line at 16× only where the connection has no other name: an address.
    @Test func `a claim follows only a line whose destination is an address`() throws {
        let agent = try Self.agent()
        let claim = try Destination.ClaimedName(
            host: DestinationTests.host("api.claimed.example"),
            source: .tlsClientHello,
            mayBeCover: false
        )
        let github = try Destinations.github()
        let service = Destination(naming: github.naming, claim: claim, category: github.category, ownerKnown: true)
        let host = try Places.host("files.drop.example", claim: "api.claimed.example")
        let address = try Places.address(.ipv4(203, 0, 113, 5), claim: "api.claimed.example")
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        for destination in [service, host] {
            let text = try #require(Words.text(
                Bursts.make(subject: agent, destination: destination, bytes: unknown),
                .inspect
            ))
            #expect(!text.contains("claimed"), "\(text)")
        }
        let addressed = Bursts.make(subject: agent, destination: address, bytes: unknown)
        #expect(Words.text(addressed, .inspect)?.contains("sent the name api.claimed.example") == true)
    }

    /// A host with no registrable domain never stands bare where a service name goes, even when the suffix list could
    /// not be read: then a host of one label reads as an address Sight doesn't recognize.
    @Test func `with no suffix list read, a host of one label still never stands bare`() throws {
        let context = SentenceContext(reserved: Registry.reserved, suffixes: .notRead, formatter: Formats.formatter)
        let agent = try Self.agent()
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        func text(_ host: String, _ depth: Depth) throws -> String? {
            let burst = try Bursts.make(subject: agent, destination: Places.host(host), bytes: unknown)
            return Sentence.connection(burst, at: Self.watermark, depth: depth, context: context)?.text
        }
        #expect(try text("intranet", .glance) == "Claude Code talked to an address Sight doesn't recognize (intranet).")
        #expect(try text("intranet", .detail) == "Talked to an address")
        #expect(try text("files.drop.example", .glance) == "Claude Code talked to files.drop.example.")
    }

    /// A line with a connection open but not seen lately is dated, like a talking one, by its newest connection.
    @Test func `a last-seen line is dated by its newest connection, not its first`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            bytes: .unknown(.notReported),
            first: SampleTime.at(9, 50),
            newest: SampleTime.at(9, 55),
            lastActivity: SampleTime.at(9, 56),
            open: 1
        )
        let lines = ConnectionTimeline.lines(of: [burst], at: Self.watermark, depth: .glance, context: Words.context)
        #expect(lines.map(\.sentence.text) == ["Claude Code was last seen talking to GitHub 6 min ago."])
        #expect(lines.map(\.time) == [SampleTime.at(9, 55)])
    }

    /// A line that closed while its hold still read as waiting has no answer, so it is held, never stopped.
    @Test func `a closed hold with no answer is marked held, never stopped`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.drop(),
            line: Bursts.hold(.waiting)
        )
        #expect(burst.isClosed)
        let lines = ConnectionTimeline.lines(of: [burst], at: Self.watermark, depth: .glance, context: Words.context)
        #expect(lines.map(\.notice) == [.held])
        #expect(lines.map(\.sentence.lead) == ["Held:"])
    }

    /// Ruling R13: a hold waits on the person whether or not a connection of it is open, so "Waiting for you." stays
    /// until the line closes, and only then goes.
    @Test func `waiting for you stays while nothing is open, until the line closes`() throws {
        let agent = try Self.agent()
        let drop = try Destinations.drop()
        let idle = Bursts.make(subject: agent, destination: drop, line: Bursts.hold(.waiting), open: 0, unsealed: true)
        #expect(idle.openConnections == 0 && !idle.isClosed)
        #expect(Words.text(idle) == "Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you.")
        #expect(Words.text(idle, .detail) == "Tried to send 1.2 MB, waiting for you")
        #expect(Words.text(idle, .inspect)?.hasSuffix("Sight held the connection and is waiting for you.") == true)
        let closed = Bursts.make(subject: agent, destination: drop, line: Bursts.hold(.waiting))
        #expect(closed.isClosed)
        for depth in Depth.allCases {
            #expect(Words.text(closed, depth)?.lowercased().contains("waiting") == false, "\(depth)")
        }
    }

    /// The helper form, and the tool beside "through", need one tool behind every connection: one whose program is
    /// not known could be another.
    @Test func `the helper form needs every connection's program known`() throws {
        let burst = try Bursts.make(
            subject: Self.agent(),
            destination: Destinations.github(),
            connections: 2,
            bytes: .unknown(.notReported),
            tools: ["npx"],
            notKnown: 1
        )
        #expect(Words.text(burst) == "Claude Code talked to GitHub.")
        #expect(Words.text(burst, .detail) == "Talked to GitHub")
        #expect(Words.text(burst, .inspect) == "Claude Code talked to GitHub.")
    }

    /// With the bundled registry's names, as the app reads them, an observed program that calls itself an agent of the
    /// registry is marked, and the agent the registry names is not.
    @Test func `with the bundled registry an observed name that reads as one of its agents is marked`() throws {
        let reserved = try ReservedNames(registry: #require(
            BundledRegistry.registry,
            "the bundled registry was refused"
        ))
        let context = SentenceContext(reserved: reserved, suffixes: Suffixes.bundled, formatter: Formats.formatter)
        let github = try Destinations.github()
        let unknown = Observed<ByteCounts>.unknown(.notReported)
        func text(_ subject: Subject) -> String? {
            let burst = Bursts.make(subject: subject, destination: github, bytes: unknown)
            return Sentence.connection(burst, at: Self.watermark, depth: .glance, context: context)?
                .reading(.styled).text
        }
        #expect(try text(Subjects.observed("Claude Code")) == "A program named Claude Code talked to GitHub.")
        #expect(try text(Subjects.observed("Claude Code Helper")) ==
            "A program named Claude Code Helper talked to GitHub.")
        #expect(try text(Self.agent()) == "Claude Code talked to GitHub.")
    }
}
