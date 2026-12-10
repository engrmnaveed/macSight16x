// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// A grant is live from its issue up to, not including, its expiry, and matches only a bound host or an address.
@Suite("Grants")
struct GrantTests {
    static let issued = PolicyTime(microseconds: 1_796_000_000_000_000)
    static let expires = issued.adding(microseconds: 3600 * PolicyTime.microsecondsPerSecond)

    static func grant(
        _ destination: Grant.Destination = .host(Fixture.domain("api.code.example")),
        subject: Grant.Subject = .actor(Fixture.agentActor)
    ) -> Grant {
        try! Grant(
            id: GrantID(rawValue: Fixture.id(1)),
            subject: subject,
            destination: destination,
            kind: .untilTime,
            issued: issued,
            expires: expires
        )
    }

    @Test(arguments: [
        (issued.adding(microseconds: -1), false),
        (issued, true),
        (expires.adding(microseconds: -1), true),
        (expires, false),
        (PolicyTime(microseconds: .min), false),
        (PolicyTime(microseconds: .max), false),
    ])
    func `a grant is live from its issue up to its expiry`(_ now: PolicyTime, live: Bool) {
        #expect(Self.grant().isLive(at: now) == live)
    }

    @Test func `a grant that does not expire after its issue is refused`() {
        for expires in [Self.issued, Self.issued.adding(microseconds: -1)] {
            #expect(throws: ModelRefusal.grantEndsBeforeItStarts) {
                try Grant(
                    id: GrantID(rawValue: Fixture.id(1)),
                    subject: .actor(.system),
                    destination: .address(Fixture.documentationAddress),
                    kind: .untilTime,
                    issued: Self.issued,
                    expires: expires
                )
            }
        }
    }

    @Test func `a session grant names a session and ends 24 hours after its issue at the latest`() throws {
        let grant = try Grant.forSession(
            id: GrantID(rawValue: Fixture.id(2)),
            root: Fixture.root,
            destination: .address(Fixture.documentationAddress),
            issued: Self.issued
        )
        #expect(grant.kind == .session)
        #expect(grant.subject == Fixture.grantSession)
        #expect(grant.expires.microseconds - grant.issued.microseconds == 86_400_000_000)
        #expect(throws: ModelRefusal.sessionGrantWithoutSession) {
            try Grant(
                id: GrantID(rawValue: Fixture.id(3)),
                subject: .actor(Fixture.agentActor),
                destination: .address(Fixture.documentationAddress),
                kind: .session,
                issued: Self.issued,
                expires: Self.expires
            )
        }
        #expect(throws: ModelRefusal.grantEndsBeforeItStarts) {
            try Grant.forSession(
                id: GrantID(rawValue: Fixture.id(4)),
                root: Fixture.root,
                destination: .address(Fixture.documentationAddress),
                issued: PolicyTime(microseconds: .max)
            )
        }
    }

    @Test func `every grant lasts 24 hours at most, however it is made`() throws {
        let day = Grant.longest
        func session(lasting length: Int64) throws -> Grant {
            try Grant(
                id: GrantID(rawValue: Fixture.id(5)),
                subject: Fixture.grantSession,
                destination: .address(Fixture.documentationAddress),
                kind: .session,
                issued: Self.issued,
                expires: Self.issued.adding(microseconds: length)
            )
        }
        #expect(try session(lasting: day).expires == Self.issued.adding(microseconds: day))
        #expect(throws: ModelRefusal.grantTooLong) { try session(lasting: day + 1) }
        // The review's case: ten years, which decoding refuses too.
        let tenYears: Int64 = 10 * 365 * day
        #expect(throws: ModelRefusal.grantTooLong) { try session(lasting: tenYears) }
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(session(lasting: day))) as? [String: Any]
        )
        object["expires"] = Self.issued.adding(microseconds: tenYears).microseconds
        let long = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: ModelRefusal.grantTooLong) { try JSONDecoder().decode(Grant.self, from: long) }
        // A grant until a time has the same limit: a permission that lasts longer is a rule.
        func untilTime(lasting length: Int64) throws -> Grant {
            try Grant(
                id: GrantID(rawValue: Fixture.id(6)),
                subject: .actor(Fixture.agentActor),
                destination: .address(Fixture.documentationAddress),
                kind: .untilTime,
                issued: Self.issued,
                expires: Self.issued.adding(microseconds: length)
            )
        }
        #expect(try untilTime(lasting: day).expires == Self.issued.adding(microseconds: day))
        #expect(throws: ModelRefusal.grantTooLong) { try untilTime(lasting: day + 1) }
        #expect(throws: ModelRefusal.grantTooLong) { try untilTime(lasting: tenYears) }
    }

    /// A grant's destination, the flow, and whether the grant covers it.
    struct Case {
        let what: String
        let destination: Grant.Destination
        let flow: FlowDestination
        let covered: Bool

        init(_ what: String, _ destination: Grant.Destination, _ flow: FlowDestination, _ covered: Bool) {
            self.what = what
            self.destination = destination
            self.flow = flow
            self.covered = covered
        }
    }

    static let matches: [Case] = [
        Case("its host, bound", .host(Fixture.domain("api.code.example")), Fixture.named("api.code.example"), true),
        Case(
            "its host in mixed case",
            .host(Fixture.domain("api.code.example")),
            Fixture.named("API.code.Example."),
            true
        ),
        Case("a name under its host", .host(Fixture.domain("code.example")), Fixture.named("api.code.example"), false),
        Case(
            "the domain above its host",
            .host(Fixture.domain("api.code.example")),
            Fixture.named("code.example"),
            false
        ),
        Case(
            "its host, claimed in a TLS server name",
            .host(Fixture.domain("api.code.example")),
            Fixture.destination([Fixture.name("api.code.example", .tlsClientHello)]),
            false
        ),
        Case(
            "its host, claimed in a DNS answer",
            .host(Fixture.domain("api.code.example")),
            Fixture.destination([Fixture.name("api.code.example", .dnsAnswer)]),
            false
        ),
        Case(
            "its host, inbound",
            .host(Fixture.domain("api.code.example")),
            Fixture.destination([Fixture.name("api.code.example")], direction: .known(.inbound)),
            false
        ),
        Case(
            "its host, in an unknown direction",
            .host(Fixture.domain("api.code.example")),
            Fixture.destination([Fixture.name("api.code.example")], direction: .unknown(.notReported)),
            false
        ),
        Case("its address", .address(Address.v4("203.0.113.7")), Fixture.at(Address.v4("203.0.113.7")), true),
        Case(
            "its address on another port",
            .address(Address.v4("203.0.113.7")),
            Fixture.destination(address: Address.v4("203.0.113.7"), port: 22),
            true
        ),
        Case(
            "its address, IPv4-mapped",
            .address(Address.v4("203.0.113.7")),
            Fixture.at(Address.v6("::ffff:203.0.113.7")),
            true
        ),
        Case("the next address", .address(Address.v4("203.0.113.7")), Fixture.at(Address.v4("203.0.113.8")), false),
        Case("an IPv6 address", .address(Address.v6("2001:db8::7")), Fixture.at(Address.v6("2001:db8::7")), true),
        Case(
            "its address, with no address known",
            .address(Address.v4("203.0.113.7")),
            Fixture.named("code.example"),
            false
        ),
    ]

    @Test(arguments: 0 ..< matches.count)
    func `a grant covers only its exact bound host or address, outbound`(_ index: Int) {
        let item = Self.matches[index]
        #expect(Self.grant(item.destination).matches(item.flow) == item.covered, "\(item.what)")
    }

    @Test func `grants code and decode, and decoding checks them again`() throws {
        let grants = try [
            Self.grant(),
            Grant.forSession(
                id: GrantID(rawValue: Fixture.id(2)),
                root: Fixture.root,
                destination: .address(Address.v6("2001:db8::7")),
                issued: Self.issued
            ),
        ]
        #expect(try Coding.throughJSON(grants) == grants)
        #expect(try Coding.throughPropertyList(grants) == grants)
        // A grant whose expiry is moved back to its issue, in its own coded form.
        var object = try #require(JSONSerialization
            .jsonObject(with: JSONEncoder().encode(Self.grant())) as? [String: Any])
        object["expires"] = object["issued"]
        let backwards = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: ModelRefusal.grantEndsBeforeItStarts) { try JSONDecoder().decode(Grant.self, from: backwards) }
    }

    @Test func `a grant never names a session with an agent key the registry would refuse`() throws {
        var root = Fixture.root
        root.agent = AgentKey(rawValue: "")
        #expect(throws: ModelRefusal.keyNotAllowed) { try Grant.Subject.session(root: root) }
        let json = try #require(String(data: JSONEncoder().encode(Fixture.grantSession), encoding: .utf8))
        let bad = json.replacingOccurrences(of: "example-agent", with: "Example")
        #expect(throws: (any Error).self) { try Coding.decode(Grant.Subject.self, json: bad) }
        let subjects = [Fixture.grantSession, Grant.Subject.actor(.system)]
        #expect(try Coding.throughJSON(subjects) == subjects)
    }

    @Test func `a grant subject coded with two kinds is refused`() throws {
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(Fixture.grantSession)) as? [String: Any]
        )
        object["actor"] = ["system": true]
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(Grant.Subject.self, from: data) }
        #expect(throws: (any Error).self) { try Coding.decode(Grant.Subject.self, json: "{}") }
    }

    /// A process that `exec`s another agent keeps its process key; a session grant for the first agent must not cover
    /// the second. Nor may it cover a later process that reuses the pid.
    @Test func `session subjects differ by agent, by start time and by the kind of rule`() throws {
        var otherAgent = Fixture.root
        otherAgent.agent = Fixture.otherAgent
        var otherStart = Fixture.root
        otherStart.process = ProcessKey(pid: Fixture.root.process.pid, startMicroseconds: 1_796_000_000_000_001)
        var otherRule = Fixture.root
        otherRule.rule = .executablePath
        let subjects = try [Fixture.root, otherAgent, otherStart, otherRule].map { try Grant.Subject.session(root: $0) }
        #expect(Set(subjects).count == 4)
        for (index, subject) in subjects.enumerated() {
            for (other, second) in subjects.enumerated() {
                #expect((subject == second) == (index == other))
            }
        }
    }
}
