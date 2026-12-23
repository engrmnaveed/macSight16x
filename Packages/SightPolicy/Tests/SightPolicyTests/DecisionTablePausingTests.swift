// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// The backstop for a compile that refuses (M3-22, policy-engine §8.3): the last table compiled for a stored policy,
/// with the current pauses. `DecisionTableBackstopTests` has what it leaves out and which table it starts from.
@Suite("Decision table: today's pauses in the last table")
struct DecisionTablePausingTests {
    /// The tables of random inputs: `SIGHT_FUZZ_SEED` sets the first seed and `SIGHT_FUZZ_COUNT` the number.
    static let run = FuzzRun(defaultCount: 300)

    /// The largest table there can be, with every share full and as much history as fits.
    static func largest(_ cap: PolicyCap, paused: [ActorRef]) throws -> DecisionTable {
        let observed = TableCostTests.Large()
        return try TableBudgetTests.largestFiles.get().compile(
            AdmittedPolicy(cap.policy(paused: paused)),
            generation: 1,
            sessions: observed.sessions,
            history: observed.history
        )
    }

    @Test func `a table read back into names builds the same table`() throws {
        let fixture = TableFixture.table
        #expect(TableBuilder(fixture).build(header: fixture.header) == fixture)
        for seed in Self.run.seeds {
            let table = try RandomInputs(seed: seed).compile()
            #expect(TableBuilder(table).build(header: table.header) == table, "seed \(seed)")
        }
        let large = TableCostTests.Large()
        let table = try PolicyCompiler(
            registry: TableFixture.registry,
            classes: large.classes,
            suffixes: TableFixture.suffixes
        ).compile(large.policy, sessions: large.sessions, history: large.history)
        #expect(TableBuilder(table).build(header: table.header) == table)
    }

    /// With room for everything, the pauses put into the last table give the table the compiler would have made of the
    /// same policy with those pauses, byte for byte, from the table as it was decoded.
    @Test func `pauses put into a table give the table a compile with those pauses gives`() throws {
        var changed = 0
        for seed in Self.run.seeds {
            let inputs = RandomInputs(seed: seed)
            let last = try TableDecoder.decode(TableEncoder.encode(inputs.compile()))
            var policy = inputs.policy
            policy.paused = RandomInputs(seed: seed &+ 0x5EED).policy.paused
            let wanted = try PolicyCompiler(
                registry: TableFixture.registry,
                classes: inputs.classes,
                suffixes: TableFixture.suffixes
            ).compile(policy, generation: 9, sessions: inputs.sessions, history: inputs.history)
            let table = try last.replacingPauses(with: policy.paused, generation: 9)
            #expect(table == wanted, "seed \(seed)")
            changed += policy.paused == inputs.policy.paused ? 0 : 1
        }
        #expect(changed * 2 > Self.run.count)
    }

    @Test(arguments: PolicyCap.allCases)
    func `from the largest table, every pause given is in the table the filter reads, and nothing else changes`(
        _ cap: PolicyCap
    ) throws {
        let last = try Self.largest(cap, paused: [])
        #expect(last.header.knownShed && last.paused.isEmpty)
        // It has no room to spare, so history gives way to the pauses.
        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        let table = try last.replacingPauses(
            with: Policy.Paused(actors: paused, allAgents: false),
            generation: 2
        )
        let read = try TableDecoder.decode(TableEncoder.encode(table))
        #expect(PolicyLimit.paused(read) == Set(paused.map(ActorName.init)))
        #expect(read.header.generation == 2 && read.header.knownShed && !read.header.allAgentsPaused)
        for section in [TableSection.services, .classes, .scopes, .nameEntries, .addressEntries, .groupEntries] {
            #expect(read.count(section) == last.count(section), "\(section)")
        }
        #expect(read.rules.map(\.id) == last.rules.map(\.id))
        #expect(read.grants.map(\.id) == last.grants.map(\.id))
        #expect(read.knownNames.count + read.knownAddresses.count < last.knownNames.count + last.knownAddresses.count)

        // Taking the pauses out again works too, and what the first table left out stays said.
        let without = try table.replacingPauses(with: .none, generation: 3)
        #expect(without.paused.isEmpty && without.header.knownShed)
    }

    /// Each thing the header says makes the evaluator stricter, so forgetting one would loosen verdicts. The table has
    /// room for everything, so nothing is left out anew.
    @Test func `what the last table's header says of what it lacks, the new one says too`() throws {
        let empty = try TableFixture.compiler.compile(CompileCase.policy())
        for lacking in 0 ..< 4 {
            func header(generation: UInt64, allAgentsPaused: Bool) -> TableHeader {
                TableHeader(
                    generation: generation,
                    knowledgeBase: empty.header.knowledgeBase,
                    registry: empty.header.registry,
                    mode: empty.header.mode,
                    settings: empty.header.settings,
                    allAgentsPaused: allAgentsPaused,
                    suffixListNotKnown: lacking == 0,
                    knownShed: lacking == 1,
                    usualUploadsShed: lacking == 2,
                    sessionsShed: lacking == 3
                )
            }
            let last = empty.with(header: header(generation: 1, allAgentsPaused: false))
            let table = try last.replacingPauses(
                with: Policy.Paused(actors: [TableFixture.appActor], allAgents: false),
                generation: 2
            )
            #expect(table.header == header(generation: 2, allAgentsPaused: false), "\(lacking)")
            #expect(PolicyLimit.paused(table) == [ActorName(TableFixture.appActor)])
            let all = last.pausingAllAgents(generation: 3)
            #expect(all.header == header(generation: 3, allAgentsPaused: true), "\(lacking)")
        }
    }

    @Test func `pauses past their shares are refused, and pausing every agent never is`() throws {
        let table = TableFixture.table
        let many = (0 ... TableBudget.pausedActors).map { try! ActorRef.agent(key: AgentKey(rawValue: "p\($0)")) }
        #expect(throws: CompileRefusal.tooManyPausedActors(count: 321, limit: 320)) {
            try table.replacingPauses(with: Policy.Paused(actors: many, allAgents: false), generation: 43)
        }
        let costly = PolicyLimit.apps(costing: TablePoolBudget.pausesBytes + 1)
        #expect(throws: CompileRefusal.pausesTooCostlyForTable(bytes: 32769)) {
            try table.replacingPauses(with: Policy.Paused(actors: costly, allAgents: false), generation: 43)
        }
        let all = table.pausingAllAgents(generation: 43)
        #expect(all.header.allAgentsPaused && all.header.generation == 43)
        #expect(all.paused == table.paused)
        // It is the table with every agent paused at once beside the pauses it had.
        let same = try table.replacingPauses(
            with: Policy.Paused(actors: TableFixture.policy.paused.actors, allAgents: true),
            generation: 43
        )
        #expect(all == same)
        #expect(try TableDecoder.decode(TableEncoder.encode(all)) == all)
    }

    @Test func `every agent can be paused at once in the largest table, and the filter reads it`() throws {
        let paused = PolicyLimit.pauses(costing: TablePoolBudget.pausesBytes, most: true)
        let last = try Self.largest(.names, paused: paused)
        let all = last.pausingAllAgents(generation: 2)
        #expect(all.encodedByteCount == last.encodedByteCount)
        let read = try TableDecoder.decode(TableEncoder.encode(all))
        #expect(read == all && read.header.allAgentsPaused)
        #expect(PolicyLimit.paused(read) == Set(paused.map(ActorName.init)))
    }

    /// What the last table said of an actor that is not paused, it still says; and a paused actor is stopped.
    @Test func `in the last table with a new pause, the actor paused is stopped and no other verdict changes`() throws {
        let last = TableFixture.table
        let actors = [
            Fixture.agentActor, TableFixture.botActor, Fixture.otherAgentActor, TableFixture.appActor, .system,
        ]
        let names = ["code.example", "paste.example", "new.example", "example.co.uk", "tracker.example"]
        let destinations = names.map(Fixture.named)
            + ["192.0.2.80", "203.0.113.9"].map { Fixture.at(Address.v4($0)) }
        let before = TableReference(last)
        for paused in actors {
            let table = try last.replacingPauses(
                with: Policy.Paused(actors: TableFixture.policy.paused.actors + [paused], allAgents: false),
                generation: 43
            )
            let after = TableReference(table)
            for actor in actors {
                for destination in destinations {
                    let flow = TableReference.Flow(actor: actor, destination: destination)
                    let wanted = actor == paused ? .stop : before.verdict(flow)
                    #expect(after.verdict(flow) == wanted, "\(paused) paused, \(actor)")
                }
            }
        }
    }
}
