// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The string pool's budget as a whole (M3-22, policy-engine §8.5): the shares fit in the pool together, so inputs that
/// were each accepted never leave a pause without room in it.
@Suite("The pool's budget: every share")
struct TablePoolBudgetTests {
    @Test func `the shares add up to less than the pool, and leave 65,487 bytes for sessions and history`() {
        #expect(TablePoolBudget.knowledgeBaseBytes == 491_520)
        #expect(TablePoolBudget.registryBytes == 32768)
        #expect(TablePoolBudget.sharesBytes == 983_089)
        // Exact, so that a limit changed in another package is looked at here.
        #expect(TablePoolBudget.leftForObservedBytes == 65487)
        #expect(TablePoolBudget.sharesBytes + TablePoolBudget.leftForObservedBytes == TableSection.strings.maximumCount)
    }

    @Test func `the presets a registry may name add 49 bytes between them, and no other string`() {
        // A scope of macOS on each preset: the presets' own strings and nothing else.
        let scopes = RegistryEntry.ScopePreset.allCases.enumerated().map { place, preset in
            Preset.named(PresetKey(preset)).scope(id: TableFixture.scopeID(place), owner: .system, project: nil)
        }
        #expect(CompileCase.policy(scopes: scopes).tablePoolBytes == TablePoolBudget.registryPresetsBytes)
    }

    /// The worst case of every share at once, for each knowledge base shape that is worst for the pool: every input is
    /// at its share to the byte, and none names a string another does, but for the preset's three categories, which the
    /// knowledge base lists too.
    @Test(arguments: KnowledgeBaseLimitFile.worst.map(\.name))
    func `with every share full at once the pool holds 983,040 bytes and every pause`(_ name: String) throws {
        let file = try KnowledgeBaseLimitFile(#require(KnowledgeBaseLimitFile.worst.first { $0.name == name }))
        #expect(file.poolBytes == TablePoolBudget.knowledgeBaseBytes)
        let registry = try RegistryLimitFile.registry(RegistryLimitFile.agents(costing: TablePoolBudget.registryBytes))
        #expect(registry.tablePoolBytes == TablePoolBudget.registryBytes)
        let compiler = try DestinationClassesPoolShareTests.compiler(registry: registry, knowledgeBase: file.bytes)
        let observed = TableCostTests.Large()

        let pauses = TablePoolBudget.pausesBytes
        let inputs: [(PolicyLimit.Shape, [ActorRef])] = [
            (.longestNames, PolicyLimit.apps(costing: pauses)),
            (.shortNames, PolicyLimit.pauses(costing: pauses)),
        ]
        for (shape, paused) in inputs {
            let policy = PolicyLimit.policy(shape, costing: TablePoolBudget.policyBytes, paused: paused)
            #expect(policy.tablePoolBytes == TablePoolBudget.policyBytes, "\(shape)")
            #expect(policy.paused.tablePoolBytes == pauses, "\(shape)")
            let admitted = try AdmittedPolicy(policy)
            let wanted = Set(paused.map(ActorName.init))

            let table = try compiler.compile(admitted, generation: 1)
            #expect(table.count(.strings) == 983_040, "\(shape)")
            #expect(
                table.count(.strings) == TablePoolBudget.sharesBytes - TablePoolBudget.registryPresetsBytes,
                "\(shape)"
            )
            #expect(PolicyLimit.paused(table) == wanted, "\(shape)")

            // With sessions and more history than is left room for, history is left out and no pause is, and the filter
            // reads every pause back from the bytes.
            let full = try compiler.compile(
                admitted,
                generation: 2,
                sessions: observed.sessions,
                history: observed.history
            )
            #expect(full.header.knownShed, "\(shape)")
            #expect(full.count(.strings) <= TableSection.strings.maximumCount, "\(shape)")
            let read = try TableDecoder.decode(TableEncoder.encode(full))
            #expect(PolicyLimit.paused(read) == wanted, "\(shape)")
            print(
                "M3-22 every share full: knowledge base of \(name), policy of \(shape), \(paused.count) paused:",
                "pool \(table.count(.strings)) bytes, table \(table.encodedByteCount) bytes; with history",
                "\(full.count(.strings)) and \(full.encodedByteCount)"
            )
        }
    }

    /// The two shares of the pool alone would let a compile refuse for the table's 1,024 actors, and lose the pauses
    /// with it, from either side:
    /// - the pauses' share holds 1,024 agents with keys of 30 bytes, and the registry adds agents of its own;
    /// - scopes for 1,021 agents beside the registry's three fill the actors and compile, and one app paused after that
    ///   is one actor more.
    ///
    /// Both are refused where they are saved, by the shares of the actors (`TableBudget`), and what those hold compiles
    /// with every pause.
    @Test func `a policy is refused where it is saved, or compiles with every pause, whatever the actors`() throws {
        let paused = PolicyLimit.agents(costing: TablePoolBudget.pausesBytes, keyBytes: 30)
        #expect(paused.count == TableSection.actors.maximumCount)
        let pauses = CompileCase.policy(paused: paused)
        #expect(pauses.paused.tablePoolBytes == TablePoolBudget.pausesBytes)
        #expect(CompileCase.refusal(pauses) == .tooManyRecords(.actors))
        #expect(AdmittedPolicyTests.refusal(pauses) == .tooManyPausedActors(count: 1024, limit: 320))

        let owners = PolicyLimit.agents(costing: 1021 * 32, keyBytes: 30).enumerated().map { place, owner in
            CompileCase.scope(place, owner: owner)
        }
        #expect(CompileCase.refusal(CompileCase.policy(scopes: owners)) == nil)
        #expect(CompileCase.refusal(CompileCase.policy(scopes: owners, paused: [TableFixture.appActor]))
            == .tooManyRecords(.actors))
        #expect(AdmittedPolicyTests.refusal(CompileCase.policy(scopes: owners))
            == .tooManyInPolicy(.actors, count: 1021, limit: 384))

        // The most of each side at once, every actor a different one.
        let apps = PolicyLimit.apps(costing: TablePoolBudget.pausesBytes, count: TableBudget.pausedActors)
        let most = CompileCase.policy(
            scopes: Array(owners.prefix(TableBudget.mostInPolicy(.actors))),
            paused: apps
        )
        let table = try TableFixture.compiler.compile(AdmittedPolicy(most), generation: 1)
        #expect(table.actors.count == 384 + 320 + 3)
        #expect(PolicyLimit.paused(table) == Set(apps.map(ActorName.init)))
    }
}
