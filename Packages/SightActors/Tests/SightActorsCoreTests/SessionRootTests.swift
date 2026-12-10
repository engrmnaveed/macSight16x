// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import Testing

@Suite("A session root, byte for byte")
struct SessionRootTests {
    static let process = Tree.key(700, at: 20)

    static func root(_ agent: String, rule: MatchRule = .codeSignature) -> SessionRoot {
        SessionRoot(process: process, agent: AgentKey(rawValue: agent), rule: rule)
    }

    @Test(arguments: [
        // An accent written as one character, and as a letter and a combining mark.
        ("caf\u{E9}-agent", "cafe\u{301}-agent"),
        // The Kelvin sign and the letter K.
        ("\u{212A}-agent", "K-agent"),
        // The Angstrom sign and the letter A with a ring.
        ("\u{212B}-agent", "\u{C5}-agent"),
    ])
    func `agent keys that only read the same are two sessions`(left: String, right: String) {
        // Swift's == on text calls these equal; a session is its agent key's bytes.
        #expect(left == right)
        let one = Self.root(left)
        let other = Self.root(right)

        #expect(one != other)
        #expect(Set([one, other]).count == 2)
        var keyed: [SessionRoot: Int] = [:]
        keyed[one] = 1
        keyed[other] = 2
        #expect(keyed.count == 2)
        #expect(SessionChain(sessions: [one], leftOut: 0, isComplete: true)
            != SessionChain(sessions: [other], leftOut: 0, isComplete: true))
    }

    @Test func `the same bytes are one session, with one hash`() {
        let one = Self.root("example-agent")
        let again = Self.root(String("example-agent".utf8.map { Character(Unicode.Scalar($0)) }))

        #expect(one == again)
        #expect(one.hashValue == again.hashValue)
        #expect(Set([one, again]).count == 1)
    }

    @Test func `the process and the kind of rule still tell sessions apart`() {
        #expect(Self.root("example-agent") != Self.root("example-agent", rule: .executablePath))
        #expect(Self.root("example-agent") != SessionRoot(
            process: Tree.key(700, at: 21),
            agent: AgentKey(rawValue: "example-agent"),
            rule: .codeSignature
        ))
    }

    @Test func `a root survives coding with its bytes`() throws {
        let root = Self.root("cafe\u{301}-agent")

        let decoded = try Coding.throughJSON(root)

        #expect(decoded == root)
        #expect(decoded.agent.rawValue.utf8.elementsEqual(root.agent.rawValue.utf8))
    }
}
