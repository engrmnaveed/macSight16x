// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Sessions come from observing, not from what the person wrote, so they never stop a policy from compiling: what
/// does not fit is left out, which reads as bounds not fully known, and the header says so; a chain out of its form
/// is held as not complete (policy-engine §8.2).
@Suite("Policy compiler: sessions are left out or marked, never refused")
struct PolicyCompilerSessionTests {
    static let compiler = PolicyCompiler(
        registry: TableFixture.emptyRegistry,
        classes: .none,
        suffixes: TableFixture.suffixes
    )

    static func session(
        _ root: SessionRoot,
        _ outer: [SessionRoot] = [],
        leftOut: Int = 0,
        complete: Bool = true
    ) -> FlowSession {
        try! FlowSession(
            root: root,
            kind: .agent,
            chain: SessionChain(sessions: outer, leftOut: leftOut, isComplete: complete),
            project: .unknown(.notReported)
        )
    }

    static var pausedPolicy: Policy {
        var policy = CompileCase.policy()
        policy.paused.allAgents = true
        return policy
    }

    @Test func `all agents paused with 1,025 sessions compiles, carries the pause, and says sessions were left out`()
        throws
    {
        let sessions = (0 ... TableSection.sessions.maximumCount)
            .map { Self.session(TableFixture.root(pid: Int32($0))) }
        let table = try Self.compiler.compile(Self.pausedPolicy, sessions: sessions)
        #expect(table.header.allAgentsPaused && table.header.sessionsShed)
        #expect(table.sessions.count == TableSection.sessions.maximumCount)
        // The one left out is the last in order.
        #expect(!table.sessions.contains { $0.root.process.pid == Int32(TableSection.sessions.maximumCount) })
        #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
        var random = TableRandom(seed: 1025)
        for _ in 0 ..< 3 {
            let shuffled = try Self.compiler.compile(Self.pausedPolicy, sessions: random.shuffled(sessions))
            #expect(TableEncoder.encode(shuffled) == TableEncoder.encode(table))
        }
        let fits = try Self.compiler.compile(Self.pausedPolicy, sessions: Array(sessions.dropLast()))
        #expect(!fits.header.sessionsShed && fits.sessions.count == TableSection.sessions.maximumCount)
    }

    @Test func `sessions whose agents would pass the actor cap are left out until the actors fit`() throws {
        let apps = (0 ..< 30).map { index in
            ActorRef.app(signature: try! AppSignature(team: "EXAMPLETM0", signingIdentifier: "com.example.a\(index)"))
        }
        let sessions = (0 ..< 1000).map { index in
            Self.session(TableFixture.root(pid: 1, agent: AgentKey(rawValue: "agent-\(index)")))
        }
        let table = try Self.compiler.compile(CompileCase.policy(paused: apps), sessions: sessions)
        #expect(table.header.sessionsShed)
        #expect(table.actors.count == TableSection.actors.maximumCount)
        #expect(table.sessions.count == TableSection.actors.maximumCount - apps.count)
        #expect(table.paused.count == apps.count)
    }

    @Test func `sessions take room before history`() throws {
        let sessions = (0 ..< 1000).map { index in
            Self.session(TableFixture.root(pid: 1, agent: AgentKey(rawValue: "agent-\(index)")))
        }
        let readers = (0 ..< 100).map { try! ActorRef.agent(key: AgentKey(rawValue: "reader-\($0)")) }
        let history = DestinationHistory(
            byActor: Dictionary(uniqueKeysWithValues: readers
                .map { ($0, [KnownDestination.service(ServiceKey.codeHost)]) }),
            onThisMac: [],
            usualUpload: [:]
        )
        let table = try Self.compiler.compile(CompileCase.policy(), sessions: sessions, history: history)
        #expect(!table.header.sessionsShed && table.header.knownShed)
        #expect(table.sessions.count == 1000 && table.knownNames.count == TableSection.actors.maximumCount - 1000)
    }

    @Test func `a root given with two different sessions is left out, and one session given twice is kept once`()
        throws
    {
        let first = Self.session(Fixture.root)
        let other = try FlowSession(
            root: Fixture.root,
            kind: .agent,
            chain: .notKnown,
            project: .known(Fixture.project)
        )
        let conflicting = try Self.compiler.compile(Self.pausedPolicy, sessions: [first, other])
        #expect(conflicting.sessions.isEmpty && conflicting.header.sessionsShed && conflicting.header.allAgentsPaused)
        let twice = try Self.compiler.compile(Self.pausedPolicy, sessions: [first, first])
        #expect(twice.sessions.count == 1 && !twice.header.sessionsShed)
    }

    @Test func `a chain that lists its own session or one session twice compiles, held as not complete`() throws {
        let other = TableFixture.root(pid: 9)
        for chain in [[other, Fixture.root], [other, other], [Fixture.root]] {
            let table = try Self.compiler.compile(Self.pausedPolicy, sessions: [Self.session(Fixture.root, chain)])
            #expect(table.header.allAgentsPaused && !table.header.sessionsShed)
            let held = try #require(table.sessions.first)
            #expect(held.outer.count == Set(chain).subtracting([Fixture.root]).count)
            #expect(!held.isComplete && held.leftOut == 0 && held.boundsNotFullyKnown)
            #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
        }
        // With four left after the repeat is dropped, the repeat is counted as left out.
        let four = (11 ... 14).map { TableFixture.root(pid: $0) }
        let table = try Self.compiler.compile(
            Self.pausedPolicy,
            sessions: [Self.session(Fixture.root, four + [four[2]])]
        )
        let held = try #require(table.sessions.first)
        #expect(held.outer.map(\.process.pid) == [11, 12, 13, 14] && held.leftOut == 1 && !held.isComplete)
    }

    @Test func `a chain of more than four, or a negative count left out, compiles with bounds not fully known`()
        throws
    {
        let five = (1 ... 5).map { TableFixture.root(pid: Int32($0)) }
        let long = try Self.compiler.compile(Self.pausedPolicy, sessions: [Self.session(Fixture.root, five)])
        let kept = try #require(long.sessions.first)
        // The outermost and the nearest three, as a chain keeps them, with the one between counted.
        #expect(kept.outer.map(\.process.pid) == [1, 3, 4, 5] && kept.leftOut == 1 && kept.boundsNotFullyKnown)
        let negative = try Self.compiler.compile(
            Self.pausedPolicy,
            sessions: [Self.session(Fixture.root, leftOut: -1)]
        )
        let held = try #require(negative.sessions.first)
        #expect(held.leftOut == 0 && !held.isComplete && held.boundsNotFullyKnown)
    }

    @Test func `a count left out as large as an Int holds compiles, clamped to the field, and a pause still reaches`()
        throws
    {
        let five = (1 ... 5).map { TableFixture.root(pid: Int32($0)) }
        let four = (11 ... 14).map { TableFixture.root(pid: $0) }
        struct Overflow {
            let chain: [SessionRoot]
            let kept: [Int32]
            let leftOut: UInt32
        }
        let cases = [
            // The session itself is listed, which adds one to the count and drops it: too few are left to say.
            Overflow(chain: [Fixture.root], kept: [], leftOut: 0),
            // Five enclosing sessions: the nearest are kept and the one between is added to the count.
            Overflow(chain: five, kept: [1, 3, 4, 5], leftOut: .max),
            // A repeat after four is dropped and counted.
            Overflow(chain: four + [four[2]], kept: [11, 12, 13, 14], leftOut: .max),
            // Both: the session itself is dropped, and the one between the five is added.
            Overflow(chain: five + [Fixture.root], kept: [1, 3, 4, 5], leftOut: .max),
        ]
        for one in cases {
            let session = Self.session(Fixture.root, one.chain, leftOut: .max)
            let table = try Self.compiler.compile(Self.pausedPolicy, sessions: [session])
            #expect(table.header.allAgentsPaused && !table.header.sessionsShed)
            let held = try #require(table.sessions.first)
            #expect(held.outer.map(\.process.pid) == one.kept)
            #expect(held.leftOut == one.leftOut && !held.isComplete && held.boundsNotFullyKnown)
            #expect(try TableDecoder.decode(TableEncoder.encode(table)) == table)
            // Beside another session, without a pause, the table still compiles and keeps both.
            let beside = Self.session(TableFixture.root(pid: 99))
            let both = try Self.compiler.compile(CompileCase.policy(), sessions: [beside, session])
            #expect(both.sessions.count == 2 && !both.header.sessionsShed)
        }
    }
}

private extension ServiceKey {
    static let codeHost = try! ServiceKey("example-code-host")
}
