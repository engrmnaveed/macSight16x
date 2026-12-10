// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightPolicy
import Testing

@Suite("Actor references")
struct ActorRefTests {
    @Test func `agent keys compare byte for byte`() {
        let plain = ActorRef.agent(key: AgentKey(rawValue: "agent-K"))
        let lookAlike = ActorRef.agent(key: AgentKey(rawValue: "agent-\u{212A}"))
        // Swift's own comparison calls the keys equal; actors must not.
        #expect(AgentKey(rawValue: "agent-K") == AgentKey(rawValue: "agent-\u{212A}"))
        #expect(plain != lookAlike)
        #expect(Set([plain, lookAlike]).count == 2)
    }

    @Test func `actors code and decode`() throws {
        let actors: [ActorRef] = try [
            .agent(key: Fixture.agent),
            .app(signature: AppSignature(team: "EXAMPLETM1", signingIdentifier: "com.example.editor")),
            .system,
        ]
        #expect(try Coding.throughJSON(actors) == actors)
        #expect(try Coding.throughPropertyList(actors) == actors)
        #expect(actors.map(\.agent) == [Fixture.agent, nil, nil])
    }
}
