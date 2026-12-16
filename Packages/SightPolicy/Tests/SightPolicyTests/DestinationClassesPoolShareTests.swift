// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What is left of the string pool for the policy and the registry beside a knowledge base at its limit (M3-22 part a).
///
/// The knowledge base's reader bounds its own share, 704 KiB of the 1 MiB pool, and only that. A policy and a registry
/// that were each accepted can still be too much together beside it, and the compile is then refused for the pool and
/// loses every pause with it (policy-engine §8.3, §8.7). Giving each input a share, so that inputs that were each
/// accepted always fit, is the next part's (the pool's budget by input); these tests state the wanted result, that the
/// compile succeeds and the table carries every pause, as known issues. When the next part makes them pass, the
/// markers come off.
@Suite("Destination classes: what the pool leaves the policy and the registry")
struct DestinationClassesPoolShareTests {
    /// A registry the registry's reader accepts, of `agents` agents with `hosts` model hosts of `hostBytes` bytes each.
    static func registry(agents: Int, hosts: Int, hostBytes: Int) throws -> AgentRegistry {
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

    @Test func `a large registry and the stated large policy beside a knowledge base at the limit keep every pause`()
        throws
    {
        // 58 agents of 16 model hosts of 240 bytes: a registry its reader accepts, with the stated large policy.
        let registry = try Self.registry(agents: 58, hosts: 16, hostBytes: 240)
        let large = TableCostTests.Large()
        let file = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostShortest)
        #expect(file.poolBytes == DestinationLimits.tablePoolBytes)
        // Each alone compiles: it is the two together that do not fit.
        let without = try Self.compiler(registry: registry, knowledgeBase: nil)
        let table = try without.compile(large.policy, sessions: large.sessions, history: large.history)
        #expect(table.paused.count == 4)
        let compiler = try Self.compiler(registry: registry, knowledgeBase: file.bytes)
        withKnownIssue("The pool has no share for the registry yet: this compile is refused for the pool") {
            let table = try compiler.compile(large.policy, sessions: large.sessions, history: large.history)
            #expect(table.paused.count == 4)
        }
    }

    @Test func `a policy of 6,000 long names beside a knowledge base at the limit keeps its pause`() throws {
        // An empty registry and one scope whose Never list has 6,000 domains of 68 bytes: 420,015 bytes of pool alone,
        // more than the 327,680 left beside a knowledge base at the limit.
        let domains = (0 ..< 6000).map {
            ScopeEntry(.domain(Fixture.domain(KnowledgeBaseLimitFile.name("n\($0)", length: 68))))
        }
        let policy = CompileCase.policy(
            scopes: [CompileCase.scope(1, never: domains)],
            paused: [Fixture.agentActor]
        )
        let file = KnowledgeBaseLimitFile(KnowledgeBaseLimitFile.mostShortest)
        let alone = try Self.compiler(registry: TableFixture.emptyRegistry, knowledgeBase: nil).compile(policy)
        #expect(alone.paused.count == 1)
        #expect(alone.count(.strings) > TableSection.strings.maximumCount - DestinationLimits.tablePoolBytes)
        let compiler = try Self.compiler(registry: TableFixture.emptyRegistry, knowledgeBase: file.bytes)
        withKnownIssue("The pool has no share for the policy yet: this compile is refused for the pool") {
            let table = try compiler.compile(policy)
            #expect(table.paused.count == 1)
        }
    }
}
