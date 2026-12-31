// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightPolicy
import Testing

/// What the registry's reader counts against what the compiler puts into the decision table's pool (M3-22): the
/// reader's limit holds only if it counts every string the compiler can take from a registry, and the shares stay
/// exact only if it counts nothing more. The registry's own package holds the reader's running count to the same rule
/// worked out again (`AgentRegistry.tablePoolBytes`); this package holds that rule to the compile.
@Suite("Registry: what it adds to the table's pool")
struct RegistryTablePoolTests {
    /// The compiler with this registry, no knowledge base and the bundled suffix list.
    static func pool(_ registry: AgentRegistry, _ policy: Policy) throws -> Int {
        try PolicyCompiler(registry: registry, classes: .none, suffixes: TableFixture.suffixes)
            .compile(policy)
            .count(.strings)
    }

    /// What the presets a registry can name add to the pool beside its own strings: the Coding agent preset's three
    /// categories, if an agent or a bot starts on it.
    static func presetBytes(_ entries: [RegistryLimitFile.Entry]) -> Int {
        let codingAgent = RegistryEntry.ScopePreset.codingAgent.rawValue
        let named = entries.contains { $0.kind != "app" && $0.defaultScope == codingAgent }
        return named ? RegistryLimitFile.codingAgentPresetBytes : 0
    }

    @Test func `the Coding agent preset's categories cost 49 bytes, and the other presets name no string`() {
        func cost(_ preset: Preset) -> Int {
            preset.mayReach.reduce(0) { total, entry in
                guard case let .category(key) = entry.target else { return total }
                return total + key.rawValue.utf8.count + 2
            }
        }
        #expect(cost(.codingAgent) == RegistryLimitFile.codingAgentPresetBytes)
        #expect(RegistryLimitFile.codingAgentPresetBytes == 49)
        #expect(cost(.modelOnly) == 0)
        #expect(cost(.assistantBot) == 0)
    }

    @Test func `the bundled registry costs 33 bytes, and compiled alone puts 82 into the pool`() throws {
        let root = URL(filePath: #filePath)
            .deletingLastPathComponent() // SightPolicyTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // SightPolicy
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent()
        let bytes = try Array(Data(contentsOf: root.appending(path: "Resources/Registry/agents.json")))
        let registry = try AgentRegistry(decoding: bytes)
        #expect(registry.tablePoolBytes == 33)
        // `claude-code`, `codex` and `copilot-cli` share the Coding agent preset and its three categories.
        #expect(try Self.pool(registry, CompileCase.policy()) == 33 + 49)
    }

    /// For random registries of agents, bots and apps on every preset, with hosts shared between entries, what the
    /// reader counts is exactly what the registry adds to the pool beside the presets' categories: compiled alone, less
    /// the hosts only apps list, which no scope reaches until a policy names them; and beside a policy that reaches
    /// every app's hosts, all of it. `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number.
    @Test func `for random registries the reader's count is what compiling the registry adds to the pool`() throws {
        let run = FuzzRun(defaultCount: 100)
        var appHostsReached = 0
        var hostsShared = 0
        for seed in run.seeds {
            let entries = RegistryLimitFile.random(seed: seed)
            let registry = try RegistryLimitFile.registry(entries)
            let count = registry.tablePoolBytes
            #expect(count == RegistryLimitFile.cost(entries), "seed \(seed)")
            let presets = Self.presetBytes(entries)

            // Alone: every agent and bot gets its preset, and so every key and host of theirs; an app's hosts that no
            // agent or bot lists are reached by nothing.
            let reached = Set(entries.filter { $0.kind != "app" }.flatMap(\.hosts))
            let appOnly = Set(entries.filter { $0.kind == "app" }.flatMap(\.hosts)).subtracting(reached)
            let unreached = appOnly.reduce(0) { $0 + $1.utf8.count + 2 }
            let alone = try Self.pool(registry, CompileCase.policy())
            #expect(alone == count - unreached + presets, "seed \(seed)")

            // A policy whose scopes, one for each app's key, reach its own model provider: the registry now adds every
            // string it was counted for. The policy's own strings, the apps' keys, are taken off by compiling it with
            // the empty registry.
            let scopes = try entries.filter { $0.kind == "app" }.enumerated().map { place, entry in
                try CompileCase.scope(
                    place + 1,
                    owner: ActorRef.agent(key: AgentKey(rawValue: entry.key)),
                    mayReach: [ScopeEntry(.ownModelProvider)]
                )
            }
            let policy = CompileCase.policy(scopes: scopes)
            let added = try Self.pool(registry, policy) - Self.pool(TableFixture.emptyRegistry, policy)
            #expect(added == count + presets, "seed \(seed)")

            appHostsReached += appOnly.isEmpty ? 0 : 1
            hostsShared += entries.flatMap(\.hosts).count > Set(entries.flatMap(\.hosts)).count ? 1 : 0
        }
        // Enough draws have hosts only apps list, and hosts two entries share, for both to be tested.
        #expect(appHostsReached * 4 > run.count)
        #expect(hostsShared * 2 > run.count)
    }
}
