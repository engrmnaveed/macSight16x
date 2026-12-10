// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What the compiler writes that its caller and the decoder rely on: the generation its caller gives, a session's
/// chain in the one form the table holds, and a check of its own table as the decoder would make it.
@Suite("Policy compiler: generation, chains and its own table")
struct PolicyCompilerTableTests {
    @Test func `the table carries the generation its caller gives, never the policy's`() throws {
        #expect(TableFixture.table.header.generation == TableFixture.generation)
        #expect(TableFixture.policy.generation != TableFixture.generation)
        let compiler = TableFixture.compiler
        let policy = TableFixture.policy
        // Two tables that differ only in sessions or only in history, compiled one after the other.
        let first = try compiler.compile(policy, generation: 100, sessions: TableFixture.sessions, history: .none)
        let second = try compiler.compile(policy, generation: 101, sessions: [], history: .none)
        let third = try compiler.compile(policy, generation: 102, sessions: [], history: TableFixture.history)
        #expect([first, second, third].map(\.header.generation) == [100, 101, 102])
        #expect(first != second && second != third)
        // The policy's own generation changes nothing in the table.
        var other = policy
        other.generation = 9999
        #expect(try compiler.compile(other, generation: 100, sessions: TableFixture.sessions) == first)
    }

    @Test func `a chain cut short with sessions left out is held as not complete, with none left out`() throws {
        let table = TableFixture.table
        let byPid = Dictionary(uniqueKeysWithValues: table.sessions.map { ($0.root.process.pid, $0) })
        let cut = try #require(byPid[78])
        #expect(cut.outer.count == 2 && cut.leftOut == 0 && !cut.isComplete && cut.boundsNotFullyKnown)
        let full = try #require(byPid[79])
        #expect(full.outer.count == 4 && full.leftOut == 2 && full.isComplete && full.boundsNotFullyKnown)
    }

    @Test func `a chain that lists its own session or one session twice is refused, and a chain cut short is not`()
        throws
    {
        func session(_ outer: [SessionRoot], leftOut: Int = 0, complete: Bool = true) throws -> FlowSession {
            try FlowSession(
                root: Fixture.root,
                kind: .agent,
                chain: SessionChain(sessions: outer, leftOut: leftOut, isComplete: complete),
                project: .unknown(.notReported)
            )
        }
        let other = TableFixture.root(pid: 9)
        #expect(try CompileCase.refusal(CompileCase.policy(), sessions: [session([other, Fixture.root])])
            == .sessionChainNotValid)
        #expect(try CompileCase.refusal(CompileCase.policy(), sessions: [session([other, other])])
            == .sessionChainNotValid)
        // Sessions left out with fewer than four listed, as a chain cut short says: held as not complete.
        for complete in [false, true] {
            let table = try TableFixture.compiler.compile(
                CompileCase.policy(),
                sessions: [session([other], leftOut: 2, complete: complete)]
            )
            let held = try #require(table.sessions.first)
            #expect(held.leftOut == 0 && !held.isComplete && held.boundsNotFullyKnown)
        }
    }

    @Test func `the compiler refuses a table it made whose rules or suffix flag do not agree, as a backstop`() throws {
        let table = TableFixture.table
        try PolicyCompiler.requireConsistent(table)
        let index = try #require(table.rules.firstIndex { $0.target == .address })
        var rules = table.rules
        let rule = rules[index]
        rules[index] = TableRule(
            id: rule.id,
            subject: rule.subject,
            verdict: rule.verdict,
            target: .host,
            counts: rule.counts
        )
        #expect(throws: CompileRefusal.ruleNotOfItsTarget) {
            try PolicyCompiler.requireConsistent(table.with(rules: rules))
        }
        // The fixture lets flows through to the domain example.co.uk, which the header may not then call unknown.
        let header = table.header
        let unknown = TableHeader(
            generation: header.generation,
            knowledgeBase: header.knowledgeBase,
            registry: header.registry,
            mode: header.mode,
            settings: header.settings,
            allAgentsPaused: header.allAgentsPaused,
            suffixListNotKnown: true,
            knownShed: header.knownShed,
            usualUploadsShed: header.usualUploadsShed
        )
        #expect(throws: CompileRefusal.passingDomainWithSuffixListNotKnown) {
            try PolicyCompiler.requireConsistent(table.with(header: unknown))
        }
    }
}
