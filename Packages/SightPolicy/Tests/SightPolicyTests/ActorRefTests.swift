// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightPolicy
import Testing

@Suite("Actor references")
struct ActorRefTests {
    @Test(arguments: [
        ("empty", ""),
        ("not ASCII", "agent-\u{212A}"),
        ("a Cyrillic letter", "\u{0430}gent"),
        ("upper case", "Example-Agent"),
        ("a space", "example agent"),
        ("65 bytes", String(repeating: "a", count: 65)),
    ])
    func `an agent key that is not the registry's form is refused`(_ what: String, key: String) {
        #expect(throws: ModelRefusal.keyNotAllowed, "\(what)") { try ActorRef.agent(key: AgentKey(rawValue: key)) }
        #expect(throws: (any Error).self, "\(what)") {
            try Coding.decode(ActorRef.self, json: "{\"agent\":\"\(key)\"}")
        }
    }

    @Test func `an agent key of the registry's form is an actor`() throws {
        let key = String(repeating: "a", count: 64)
        #expect(try ActorRef.agent(key: AgentKey(rawValue: key)).agent == AgentKey(rawValue: key))
        #expect(try ActorRef.agent(key: AgentKey(rawValue: "a")).agent == AgentKey(rawValue: "a"))
    }

    @Test func `apps are told apart by their signing identifier as well as their team`() throws {
        let editor = try ActorRef.app(signature: AppSignature(
            team: "EXAMPLETM1",
            signingIdentifier: "com.example.editor"
        ))
        let viewer = try ActorRef.app(signature: AppSignature(
            team: "EXAMPLETM1",
            signingIdentifier: "com.example.viewer"
        ))
        let other = try ActorRef.app(signature: AppSignature(
            team: "EXAMPLETM2",
            signingIdentifier: "com.example.editor"
        ))
        #expect(editor != viewer)
        #expect(editor != other)
        #expect(Set([editor, viewer, other]).count == 3)
    }

    @Test func `actors code and decode`() throws {
        let actors: [ActorRef] = try [
            Fixture.agentActor,
            .app(signature: AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.editor")),
            .system,
        ]
        #expect(try Coding.throughJSON(actors) == actors)
        #expect(try Coding.throughPropertyList(actors) == actors)
        #expect(actors.map(\.agent) == [Fixture.agent, nil, nil])
        for json in [#"{}"#, #"{"system":false}"#, #"{"system":true,"agent":"example-agent"}"#] {
            #expect(throws: (any Error).self, "\(json)") { try Coding.decode(ActorRef.self, json: json) }
        }
    }
}
