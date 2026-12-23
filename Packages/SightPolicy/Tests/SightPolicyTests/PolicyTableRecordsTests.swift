// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// What a policy is counted to take of the table's sections against what compiling it puts there (M3-22): the shares
/// bound the table only if nothing the compiler makes is left out of the count, and refuse no policy that fits only if
/// nothing more is counted.
@Suite("Policy: what it adds to the table's sections")
struct PolicyTableRecordsTests {
    /// The sections a policy's scopes, rules and grants put records in.
    static let sections: [TableSection] = [
        .actors, .scopes, .nameEntries, .addressEntries, .groupEntries, .rules, .grants,
    ]

    /// The four agents of `RandomInputs`, each with as many model hosts as an entry may list.
    static let registry: AgentRegistry = try! RegistryLimitFile.registry(RandomInputs.agents.map { key in
        RegistryLimitFile.Entry(
            key: key.rawValue,
            hosts: (0 ..< RegistryLimits.modelHosts).map { "m\($0).\(key.rawValue).example" }
        )
    })

    static func compiler(_ registry: AgentRegistry) -> PolicyCompiler {
        PolicyCompiler(registry: registry, classes: .none, suffixes: TableFixture.suffixes)
    }

    /// The policy without the entries that reach the agent's own model provider.
    static func withoutModelProvider(_ policy: Policy) -> Policy {
        var policy = policy
        for place in policy.scopes.indices {
            policy.scopes[place].never.removeAll { $0.target == .ownModelProvider }
            policy.scopes[place].alwaysAsk.removeAll { $0.target == .ownModelProvider }
            policy.scopes[place].mayReach.removeAll { $0.target == .ownModelProvider }
        }
        policy.rules.removeAll { $0.destination.target == .ownModelProvider }
        return policy
    }

    /// The scopes a table holds for each agent from the policy, and the entries of their lists.
    static func agents(in table: DecisionTable) -> [AgentKey: Policy.OfOneAgent] {
        var agents: [AgentKey: Policy.OfOneAgent] = [:]
        for scope in table.scopes where !scope.fromRegistry && table.actors[Int(scope.owner)].kind == .agent {
            let key = AgentKey(rawValue: CompileCase.text(table, table.actors[Int(scope.owner)].first))
            agents[key, default: Policy.OfOneAgent()].scopes += 1
            agents[key, default: Policy.OfOneAgent()].entries += scope.lists.reduce(0) { sum, list in
                sum + Int(list.names) + Int(list.addresses) + Int(list.groups)
            }
        }
        return agents
    }

    /// `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number.
    @Test func `for random policies the count is never less than what compiling adds to a section`() throws {
        let run = FuzzRun(defaultCount: 300)
        let registryOnly = try Self.compiler(Self.registry).compile(CompileCase.policy())
        var reached: Set<TableSection> = []
        for seed in run.seeds {
            var policy = RandomInputs(seed: seed).policy
            policy.paused = .none

            // With a registry that lists the most hosts, the compile adds no more than the count.
            let most = policy.tableRecords.sections
            #expect(Set(most.keys) == Set(Self.sections), "seed \(seed)")
            let table = try Self.compiler(Self.registry).compile(policy)
            for section in Self.sections {
                let count = most[section, default: 0]
                #expect(table.count(section) <= count + registryOnly.count(section), "seed \(seed), \(section)")
                if count > 0 {
                    reached.insert(section)
                }
            }

            // With nothing that depends on the registry, the count is what the compile adds, records and bytes.
            let plain = Self.withoutModelProvider(policy)
            let alone = try Self.compiler(TableFixture.emptyRegistry).compile(plain)
            for section in Self.sections {
                #expect(alone.count(section) == plain.tableRecords.sections[section], "seed \(seed), \(section)")
            }
            let bytes = plain.tablePoolBytes + TableBudget.bytes { plain.tableRecords.sections[$0, default: 0] }
            #expect(alone.encodedByteCount == TableLimits.firstSectionOffset + bytes, "seed \(seed)")

            // The same for what each agent's own scopes come to.
            #expect(plain.tableRecords.agents == Self.agents(in: alone), "seed \(seed)")
            for (agent, own) in Self.agents(in: table) {
                let count = policy.tableRecords.agents[agent] ?? Policy.OfOneAgent()
                #expect(own.scopes <= count.scopes && own.entries <= count.entries, "seed \(seed), \(agent)")
            }
        }
        // Enough was drawn for every section to be tested.
        #expect(reached == Set(Self.sections))
    }

    @Test func `an agent's own model provider counts as the most hosts an entry may list, once for its ports`() throws {
        let anywhere = ScopeEntry(.ownModelProvider)
        let secure = ScopeEntry(.ownModelProvider, ports: PortRange(443))
        let scope = CompileCase.scope(1, owner: Fixture.agentActor, mayReach: [anywhere, secure, anywhere])
        let policy = CompileCase.policy(scopes: [scope])
        #expect(policy.tableRecords.sections[.nameEntries] == 2 * 16)
        // It is what the compile adds if the registry lists that many.
        #expect(try Self.compiler(Self.registry).compile(policy).nameEntries.count
            == 2 * 16 + 3 * 16)
        // An owner or a subject that is no agent has none, and connected services are nothing yet.
        let app = CompileCase.scope(1, owner: TableFixture.appActor, mayReach: [anywhere])
        #expect(CompileCase.policy(scopes: [app]).tableRecords.sections[.nameEntries] == 0)
        let rule = Rule(id: TableFixture.ruleID(1), subject: .everyone, destination: anywhere, verdict: .pass)
        #expect(CompileCase.policy(rules: [rule]).tableRecords.sections[.nameEntries] == 0)
        var own = rule
        own.subject = Fixture.projectSubject
        #expect(CompileCase.policy(rules: [own]).tableRecords.sections[.nameEntries] == 16)
        let connected = CompileCase.scope(1, mayReach: [ScopeEntry(.connectedServices)])
        let none = CompileCase.policy(scopes: [connected]).tableRecords.sections
        #expect(none[.nameEntries] == 0 && none[.addressEntries] == 0 && none[.groupEntries] == 0)
    }

    @Test func `an entry on a public suffix is counted, though it is left out of the table`() throws {
        let suffix = ScopeEntry(.domain(Fixture.domain("github.io")))
        let policy = CompileCase.policy(scopes: [CompileCase.scope(1, mayReach: [suffix])])
        #expect(policy.tableRecords.sections[.nameEntries] == 1)
        #expect(try Self.compiler(TableFixture.emptyRegistry).compile(policy).nameEntries.isEmpty)
    }

    /// The stated large policy (`TableCostTests.Large`): 67 per cent of its share of the bytes.
    @Test func `the stated large policy takes 1,919,653 bytes of its 2,883,584`() {
        let policy = TableCostTests.Large().policy
        let records = policy.tableRecords.sections
        #expect(records == [
            .actors: 64, .scopes: 320, .nameEntries: 70920, .addressEntries: 24215, .groupEntries: 5678,
            .rules: 1000, .grants: 1000,
        ])
        #expect(policy.tablePoolBytes + TableBudget.bytes { records[$0, default: 0] } == 1_919_653)
    }
}
