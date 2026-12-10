// SPDX-License-Identifier: Apache-2.0

import Foundation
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

    @Test func `a key held in text that is not stored as UTF-8 compares by its bytes too`() {
        // Text bridged from Foundation may not be stored contiguously as UTF-8; it is compared byte for byte all the
        // same.
        let bridged = NSString(string: "cafe\u{301}-agent") as String
        let native = "cafe\u{301}-agent"

        #expect(Self.root(bridged) == Self.root(native))
        #expect(Self.root(bridged).hashValue == Self.root(native).hashValue)
        #expect(Self.root(NSString(string: "caf\u{E9}-agent") as String) != Self.root(native))
    }
}

/// Recognizes two made-up agents whose keys read the same but differ in their bytes: an accent as one character,
/// and as a letter and a combining mark.
struct LookAlikeKeys: SessionRootRecognizer {
    static let composed = AgentKey(rawValue: "caf\u{E9}-agent")
    static let decomposed = AgentKey(rawValue: "cafe\u{301}-agent")
    static let composedProgram = Program.adHoc("/opt/example/agents/composed", id: "example-composed")
    static let decomposedProgram = Program.adHoc("/opt/example/agents/decomposed", id: "example-decomposed")

    func sessionRoot(_ process: ObservedProcess) -> AgentMatch? {
        guard case let .known(path) = process.executablePath else { return nil }
        switch path.untrusted {
        case "/opt/example/agents/composed": return AgentMatch(agent: Self.composed, rule: .executablePath)
        case "/opt/example/agents/decomposed": return AgentMatch(agent: Self.decomposed, rule: .executablePath)
        default: return nil
        }
    }
}

@Suite("Agent keys in the resolver, byte for byte")
struct ResolverAgentKeyBytesTests {
    static let resolver = LineageResolver(recognizer: LookAlikeKeys())

    @Test func `a child that runs an agent whose key only reads like its parent's starts a session of its own`() {
        var tree = Tree()
        let parent = tree.add(700, at: 20, parent: Tree.launchd, LookAlikeKeys.decomposedProgram)
        let child = tree.add(701, at: 21, parent: parent, LookAlikeKeys.composedProgram)
        var memory = AttributionMemory()

        let answer = Self.resolver.resolve(child, in: tree.snapshot, memory: &memory)

        let outer = SessionRoot(process: parent, agent: LookAlikeKeys.decomposed, rule: .executablePath)
        #expect(answer.session == SessionRoot(process: child, agent: LookAlikeKeys.composed, rule: .executablePath))
        #expect(answer.enclosing == Fixture.inside(outer))
    }

    @Test func `a root that runs an agent whose key only reads like its own in its place starts a new session`() {
        var tree = Tree()
        let root = tree.add(700, at: 20, parent: Tree.launchd, LookAlikeKeys.decomposedProgram)
        var memory = AttributionMemory()
        _ = Self.resolver.resolve(root, in: tree.snapshot, memory: &memory)

        tree.exec(root, LookAlikeKeys.composedProgram)
        let answer = Self.resolver.resolve(root, in: tree.snapshot, memory: &memory)

        let first = SessionRoot(process: root, agent: LookAlikeKeys.decomposed, rule: .executablePath)
        #expect(answer.session == SessionRoot(process: root, agent: LookAlikeKeys.composed, rule: .executablePath))
        #expect(answer.enclosing == Fixture.inside(first))
    }
}
