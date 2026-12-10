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
    static let session = FlowActor.Session(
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
        let keys = Self.actors.map { FlowKey(actor: $0, destination: destination, transport: .tcp) }
            + [FlowKey(actor: .notKnown, destination: Fixture.destination(address: nil), transport: .udp)]
        #expect(try Coding.throughJSON(keys) == keys)
        #expect(try Coding.throughPropertyList(keys) == keys)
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
}
