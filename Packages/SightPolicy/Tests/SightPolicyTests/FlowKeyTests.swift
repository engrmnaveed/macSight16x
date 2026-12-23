// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightPolicy
import Testing

/// A flow key carries what the evaluator reads, codes as itself, and compares names byte for byte.
@Suite("Flow keys")
struct FlowKeyTests {
    static let session = try! FlowActor.Session(
        root: Fixture.root,
        kind: .agent,
        chain: SessionChain(sessions: [], leftOut: 0, isComplete: true),
        project: .known(Fixture.project)
    )

    static let actors: [FlowActor] = [
        .session(session),
        .app(signature: try! AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.editor")),
        .app(signature: nil),
        .possibleAgent(signature: nil),
        .system(strength: .observed),
        .system(strength: .incomplete),
        .program,
        .notKnown,
    ]

    @Test func `flow keys code and decode as themselves`() throws {
        let destination = Fixture.destination(
            [Fixture.name("api.code.example", .flow), Fixture.name("Code.Example", .tlsClientHello)],
            address: Address.v6("2001:db8::7")
        )
        var keys: [FlowKey] = []
        for (isNotKept, isOther) in [(false, false), (true, false), (false, true)] {
            keys += Self.actors.map { actor in
                FlowKey(
                    actor: actor,
                    destination: destination,
                    transport: .tcp,
                    historyIsNotKept: isNotKept,
                    isOtherAccount: isOther
                )
            }
        }
        keys.append(FlowKey(
            actor: .notKnown,
            destination: Fixture.destination(address: nil),
            transport: .udp,
            historyIsNotKept: false,
            isOtherAccount: false
        ))
        #expect(try Coding.throughJSON(keys) == keys)
        #expect(try Coding.throughPropertyList(keys) == keys)
    }

    @Test(arguments: ["isOtherAccount", "historyIsNotKept"])
    func `a coded flow key that leaves out a fact its caller must give is refused`(fact: String) throws {
        let key = FlowKey(
            actor: .program,
            destination: Fixture.named("code.example"),
            transport: .tcp,
            historyIsNotKept: false,
            isOtherAccount: false
        )
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(key)) as? [String: Any])
        #expect(object.removeValue(forKey: fact) != nil)
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(throws: (any Error).self) { try JSONDecoder().decode(FlowKey.self, from: data) }
    }

    @Test func `a decoded destination still sorts its names by source`() throws {
        let destination = Fixture.destination([Fixture.name("api.code.example", .tlsClientHello)])
        let decoded = try Coding.throughJSON(destination)
        let entry = ScopeEntry(.domain(Fixture.domain("code.example")))
        let expansion = StandInExpansion()
        #expect(entry.match(decoded, effect: .tightens, agent: nil, expansion: expansion) == .unconfirmed)
        #expect(entry.match(decoded, effect: .loosens, agent: nil, expansion: expansion) == nil)
    }

    @Test func `destinations compare names byte for byte`() {
        let plain = Fixture.named("Kit.example")
        let lookAlike = Fixture.named("\u{212A}it.example")
        // Swift's own comparison calls the names equal; destinations must not.
        #expect(ObservedString("Kit.example") == ObservedString("\u{212A}it.example"))
        #expect(plain != lookAlike)
        #expect(plain == Fixture.named("Kit.example"))
        #expect(plain != Fixture.destination([Fixture.name("Kit.example", .tlsClientHello)]))
        #expect(plain != Fixture.destination([Fixture.name("Kit.example")], port: 80))
        #expect(plain != Fixture.destination([Fixture.name("Kit.example")], direction: .known(.inbound)))
    }

    @Test func `destinations differ when only whether a name was cut differs`() throws {
        let whole = Fixture.destination([Fixture.name("code.example")])
        let json = Data(#"{"text":"code.example","truncated":true}"#.utf8)
        let cut = try ObservedHostName(name: JSONDecoder().decode(ObservedString.self, from: json), source: .flow)
        let marked = Fixture.destination([cut])
        #expect(whole != marked)
        #expect(whole == Fixture.destination([Fixture.name("code.example")]))
    }

    @Test func `a session never holds an agent key the registry would refuse, its own or an outer one`() throws {
        var bad = Fixture.root
        bad.agent = AgentKey(rawValue: "agent-\u{212A}")
        let none = SessionChain(sessions: [], leftOut: 0, isComplete: true)
        let outer = SessionChain(sessions: [bad], leftOut: 0, isComplete: true)
        #expect(throws: ModelRefusal.keyNotAllowed) {
            try FlowActor.Session(root: bad, kind: .agent, chain: none, project: .unknown(.notReported))
        }
        #expect(throws: ModelRefusal.keyNotAllowed) {
            try FlowActor.Session(root: Fixture.root, kind: .bot, chain: outer, project: .unknown(.notReported))
        }
        let json = try #require(String(data: JSONEncoder().encode(Self.session), encoding: .utf8))
        let badJSON = json.replacingOccurrences(of: "example-agent", with: "")
        #expect(throws: (any Error).self) { try Coding.decode(FlowActor.Session.self, json: badJSON) }
    }

    @Test func `destinations differ when only the count of names left out differs`() throws {
        let destination = Fixture.destination([Fixture.name("code.example")])
        let object = try #require(JSONSerialization
            .jsonObject(with: JSONEncoder().encode(destination)) as? [String: Any])
        var counted = object
        counted["namesLeftOut"] = 3
        let decoded = try JSONDecoder().decode(
            FlowDestination.self,
            from: JSONSerialization.data(withJSONObject: counted)
        )
        #expect(decoded.namesLeftOut == 3)
        #expect(decoded != destination)
        #expect(decoded.names == destination.names)
    }

    @Test func `destinations differ when only a name's bytes differ, under the same source`() {
        let kit = Fixture.destination([Fixture.name("kit.example", .dnsAnswer)])
        let kat = Fixture.destination([Fixture.name("kat.example", .dnsAnswer)])
        #expect(kit != kat)
        #expect(kit == Fixture.destination([Fixture.name("kit.example", .dnsAnswer)]))
    }

    @Test func `a negative count of names left out is refused, and a large one holds at the largest`() throws {
        let object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(Fixture.named("code.example"))) as? [String: Any]
        )
        var negative = object
        negative["namesLeftOut"] = -1
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(FlowDestination.self, from: JSONSerialization.data(withJSONObject: negative))
        }
        // Seventeen DNS answers leave one out, and a recorded count at the largest stays there.
        let many = (0 ..< 17).map { Fixture.name("n\($0).example", .dnsAnswer) }
        var full = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(Fixture.destination(many))) as? [String: Any]
        )
        full["names"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(many))
        full["namesLeftOut"] = Int.max
        let decoded = try JSONDecoder().decode(FlowDestination.self, from: JSONSerialization.data(withJSONObject: full))
        #expect(decoded.namesLeftOut == Int.max)
    }

    /// The review's probe, which no longer compiles, because the checked properties are constants:
    ///
    ///     var session = try FlowSession(root: valid, kind: .agent, chain: .none, project: .unknown(.notReported))
    ///     session.root = SessionRoot(process: valid.process, agent: AgentKey(rawValue: ""), rule: .codeSignature)
    ///     session.chain = SessionChain(sessions: [session.root], leftOut: 0, isComplete: true)
    ///
    /// The test below checks the same at run time, for every stored property of every checked type.
    @Test func `a checked value cannot be changed after it is made`() {
        func writable<Root, Value>(_ path: KeyPath<Root, Value>) -> Bool {
            path is WritableKeyPath<Root, Value>
        }
        let paths: [(String, Bool)] = [
            ("FlowSession.root", writable(\FlowSession.root)),
            ("FlowSession.kind", writable(\FlowSession.kind)),
            ("FlowSession.chain", writable(\FlowSession.chain)),
            ("FlowSession.project", writable(\FlowSession.project)),
            ("ActorRef.kind", writable(\ActorRef.kind)),
            ("RuleSubject.kind", writable(\RuleSubject.kind)),
            ("GrantSubject.kind", writable(\GrantSubject.kind)),
            ("Grant.subject", writable(\Grant.subject)),
            ("Grant.kind", writable(\Grant.kind)),
            ("Grant.issued", writable(\Grant.issued)),
            ("Grant.expires", writable(\Grant.expires)),
            ("PolicySettings.noteFrom", writable(\PolicySettings.noteFrom)),
            ("PolicySettings.holdFrom", writable(\PolicySettings.holdFrom)),
            ("PolicySettings.holdTimeoutSeconds", writable(\PolicySettings.holdTimeoutSeconds)),
            ("PolicySettings.holdCapSeconds", writable(\PolicySettings.holdCapSeconds)),
            ("AppSignature.team", writable(\AppSignature.team)),
            ("AppSignature.signingIdentifier", writable(\AppSignature.signingIdentifier)),
            ("CategoryKey.rawValue", writable(\CategoryKey.rawValue)),
            ("ServiceKey.rawValue", writable(\ServiceKey.rawValue)),
            ("PortRange.lowest", writable(\PortRange.lowest)),
            ("PortRange.highest", writable(\PortRange.highest)),
            ("AddressRange.length", writable(\AddressRange.length)),
            ("FlowDestination.names", writable(\FlowDestination.names)),
            ("FlowDestination.namesLeftOut", writable(\FlowDestination.namesLeftOut)),
            ("FlowDestination.secondNamesLeftOut", writable(\FlowDestination.secondNamesLeftOut)),
        ]
        for (name, isWritable) in paths {
            #expect(!isWritable, "\(name)")
        }
    }
}
