// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The data files' shares of the string pool (M3-22): the knowledge base's reader bounds its share at 480 KiB and the
/// registry's reader its own at 32 KiB, each counted as the pool counts its strings, so a policy beside both at their
/// limits keeps every pause. The two cases the review of the first part found are held here: a large registry, which
/// the registry's reader now refuses, restated at the registry's limit; and a policy of 6,000 long names, which now
/// fits as it is. The policy's own shares are held by `AdmittedPolicyTests`, and all of them together by
/// `TablePoolBudgetTests`.
@Suite("The pool's budget: the data files' shares")
struct DestinationClassesPoolShareTests {
    /// A registry the registry's reader reads or refuses, of `agents` agents with `hosts` model hosts of `hostBytes`
    /// bytes each: the review's shape.
    static func registry(agents: Int, hosts: Int, hostBytes: Int) throws(RegistryRefusal) -> AgentRegistry {
        let entries = (0 ..< agents).map { number -> String in
            let names = (0 ..< hosts)
                .map { "\"" + KnowledgeBaseLimitFile.name("h\(number)x\($0)", length: hostBytes) + "\"" }
            let team = "TM" + String(format: "%08d", number)
            return """
            {"key":"registry-agent-\(number)","name":"Registry Agent \(number)","vendor":"Example Vendor",\
            "kind":"agent","surface":"cli","sessionRoot":true,\
            "match":[{"kind":"codeSignature","teamId":"\(team)","signingId":"com.example.registry\(number)"}],\
            "modelHosts":[\(names.joined(separator: ","))],"defaultScope":"coding-agent"}
            """
        }
        let file = """
        {"schema":1,"kind":"agents","sequence":9,"updated":"2026-12-16","agents":[\(entries.joined(separator: ","))]}
        """
        return try AgentRegistry(decoding: Array(file.utf8))
    }

    static func compiler(registry: AgentRegistry, knowledgeBase: [UInt8]?) throws -> PolicyCompiler {
        guard let knowledgeBase else {
            return PolicyCompiler(registry: registry, classes: .none, suffixes: TableFixture.suffixes)
        }
        return try PolicyCompiler(
            registry: registry,
            registryIdentity: TableFixture.registryIdentity,
            knowledgeBase: DestinationClassesLargeTests.knowledgeBase(knowledgeBase),
            knowledgeBaseDigest: KnowledgeBaseFixture.digest
        )
    }

    @Test func `the review's large registry is refused by the registry's reader, at its ninth entry`() throws {
        // 58 agents of 16 model hosts of 240 bytes: 225,668 bytes of the pool, which the reader no longer accepts.
        #expect(throws: RegistryRefusal.tooCostlyForTable) { try Self.registry(agents: 58, hosts: 16, hostBytes: 240) }
        // Each agent costs its key, 18 bytes, and 16 hosts of 242: eight of them fit in 32 KiB, and a ninth does not.
        let eight = try Self.registry(agents: 8, hosts: 16, hostBytes: 240)
        #expect(eight.tablePoolBytes == 8 * (18 + 16 * 242))
        #expect(throws: RegistryRefusal.tooCostlyForTable) { try Self.registry(agents: 9, hosts: 16, hostBytes: 240) }
    }

    @Test func `a registry at its share and the large policy beside a knowledge base at its share keep every pause`()
        throws
    {
        // Agents on the Coding agent preset with the longest keys and hosts, filled to the registry's share exactly.
        let entries = RegistryLimitFile.agents(costing: RegistryLimits.tablePoolBytes)
        let registry = try RegistryLimitFile.registry(entries)
        #expect(registry.tablePoolBytes == RegistryLimits.tablePoolBytes)
        // Alone, it puts exactly that into the pool, and the preset's three categories.
        let alone = try Self.compiler(registry: registry, knowledgeBase: nil).compile(CompileCase.policy())
        #expect(alone.count(.strings) == RegistryLimits.tablePoolBytes + RegistryLimitFile.codingAgentPresetBytes)

        let large = TableCostTests.Large()
        let file = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostShortest)
        #expect(file.poolBytes == DestinationLimits.tablePoolBytes)
        let compiler = try Self.compiler(registry: registry, knowledgeBase: file.bytes)
        let without = try compiler.compile(large.policy)
        #expect(without.paused.count == 4)
        let table = try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
        #expect(table.paused.count == large.policy.paused.actors.count)
        #expect(table.paused.count == 4)
        #expect(table.count(.strings) <= TableSection.strings.maximumCount)
        #expect(table.encodedByteCount <= TableLimits.totalBytes)
        print(
            "M3-22 registry at its share: \(entries.count) agents; with a knowledge base at its share and the large",
            "policy \(without.count(.strings)) bytes of pool; left for history",
            "\(TableSection.strings.maximumCount - without.count(.strings)) bytes; with history",
            "\(table.count(.strings)) bytes"
        )
    }

    @Test func `a policy of 6,000 long names beside a knowledge base at its share keeps its pause`() throws {
        // An empty registry and a scope of macOS whose Never list has 6,000 domains of 68 bytes: 420,000 bytes of pool,
        // and 15 for the paused agent's key.
        let domains = (0 ..< 6000).map {
            ScopeEntry(.domain(Fixture.domain(KnowledgeBaseLimitFile.name("n\($0)", length: 68))))
        }
        let policy = CompileCase.policy(
            scopes: [CompileCase.scope(1, owner: .system, never: domains)],
            paused: [Fixture.agentActor]
        )
        let file = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostShortest)
        let alone = try Self.compiler(registry: TableFixture.emptyRegistry, knowledgeBase: nil).compile(policy)
        #expect(alone.paused.count == 1)
        #expect(alone.count(.strings) == 420_015)
        // It is within the policy's own share, with 5,984 bytes to spare.
        #expect(policy.tablePoolBytes == 420_000)
        #expect(TablePoolBudget.policyBytes - policy.tablePoolBytes == 5984)
        #expect(try AdmittedPolicy(policy).policy == policy)
        // More than the 327,680 bytes a knowledge base at the first part's limit, 704 KiB, left: the case the review
        // found. Beside one at 480 KiB, it fits.
        #expect(alone.count(.strings) > TableSection.strings.maximumCount - 720_896)
        #expect(alone.count(.strings) <= TableSection.strings.maximumCount - DestinationLimits.tablePoolBytes)
        let compiler = try Self.compiler(registry: TableFixture.emptyRegistry, knowledgeBase: file.bytes)
        let table = try compiler.compile(policy)
        #expect(table.paused.count == 1)
        #expect(table.count(.strings) == alone.count(.strings) + DestinationLimits.tablePoolBytes)
    }
}
