// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// Measures what a pause costs the app before the table is sent (M3-22): admitting the policy, compiling it, and the
/// backstop, for the stated large policy and for the largest a table can hold. It is only meaningful in a release
/// build, so it runs only when asked for, as `TableCostTests` does, with `--filter PauseCostTests`. The figures in
/// docs/engineering/policy-engine.md §8.5 come from it.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "policy"))
struct PauseCostTests {
    /// The median of five runs, in milliseconds.
    static func median(_ body: () throws -> Void) throws -> Double {
        try (0 ..< 5).map { _ in try TableCostTests.milliseconds(body) }.sorted()[2]
    }

    static func measure(_ name: String, _ policy: Policy, _ compiler: PolicyCompiler) throws {
        let large = TableCostTests.Large()
        let admitted = try AdmittedPolicy(policy)
        let table = try compiler.compile(
            admitted,
            generation: 1,
            sessions: large.sessions,
            history: large.history
        )
        let admitting = try median { _ = try AdmittedPolicy(policy) }
        let checking = try median { _ = try compiler.admit(policy, changedFrom: admitted) }
        let compiling = try median {
            _ = try compiler.compile(admitted, generation: 2, sessions: large.sessions, history: large.history)
        }
        let replacing = try median { _ = try table.replacingPauses(with: policy.paused, generation: 2) }
        let all = try median { _ = table.pausingAllAgents(generation: 2) }
        print(String(
            format: "M3-22 %@, %d bytes: admit %.1f ms (%.1f with the suffix list), compile %.1f ms, "
                + "pauses into the last table %.1f ms, all agents %.3f ms",
            name, table.encodedByteCount, admitting, checking, compiling, replacing, all
        ))
    }

    @Test func `what a pause costs, for the stated large policy and for the largest`() throws {
        let large = TableCostTests.Large()
        try Self.measure("the stated large policy", large.policy, PolicyCompiler(
            registry: TableFixture.registry,
            classes: large.classes,
            suffixes: TableFixture.suffixes
        ))
        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        let compiler = try TableBudgetTests.largestFiles.get()
        for cap in PolicyCap.allCases {
            try Self.measure("every share full, \(cap)", cap.policy(paused: paused), compiler)
        }
    }
}
