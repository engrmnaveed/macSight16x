// SPDX-License-Identifier: Apache-2.0

import SightNet
@testable import SightPolicy
import Testing

/// Which class of the knowledge base a signal reads, on knowledge bases made for it (policy-engine §4).
@Suite("Flow signals: the class that is read")
struct FlowSignalsClassTests {
    typealias Case = SignalCase

    static func table(_ services: [DestinationClasses.Service]) throws -> DecisionTable {
        try PolicyCompiler(
            registry: TableFixture.registry,
            classes: DestinationClasses(identity: TableFixture.identity, services: services),
            suffixes: TableFixture.suffixes
        ).compile(CompileCase.policy())
    }

    @Test func `a category lowers the score only where the service is marked as lowering it`() throws {
        func lowering(_ scoring: DestinationClasses.Scoring) throws -> LoweringCategory? {
            let service = TableFixture.service("host", "code-hosting", domains: ["host.example"], scoring: scoring)
            return try Case.signals(Fixture.named("host.example"), in: Self.table([service])).lowering
        }
        #expect(try lowering(.lowersScore) == .codeHosting)
        #expect(try lowering([]) == nil)
        #expect(try lowering(.movesDataOut) == nil)
    }

    @Test func `of the blocks that hold an address the longest one's service is read`() throws {
        // Listed in both orders, so that neither the file's order nor the shortest block can decide.
        let wide = TableFixture.service(
            "wide", "code-hosting", domains: [], blocks: ["203.0.113.0/24"], scoring: .lowersScore
        )
        let narrow = TableFixture.service("narrow", "documentation", domains: [], blocks: ["203.0.113.0/28"])
        let narrowest = TableFixture.service(
            "a-narrowest", "model-providers", domains: [], blocks: ["203.0.113.8/30"], scoring: .lowersScore
        )
        for services in [[wide, narrow, narrowest], [narrowest, narrow, wide]] {
            let table = try Self.table(services)
            func lowering(_ address: String) -> LoweringCategory? {
                Case.signals(Fixture.at(Address.v4(address)), in: table).lowering
            }
            #expect(lowering("203.0.113.200") == .codeHosting)
            #expect(lowering("203.0.113.1") == nil)
            #expect(lowering("203.0.113.9") == .modelProvider)
        }
    }
}
