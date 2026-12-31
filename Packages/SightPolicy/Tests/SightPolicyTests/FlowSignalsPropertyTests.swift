// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Properties of the signals over random tables, flows and facts. Every failure names its seed, which
/// `SIGHT_FUZZ_SEED` runs again.
@Suite("Flow signals: properties")
struct FlowSignalsPropertyTests {
    static let flowsPerTable = 40

    /// A random table, with the header's flags drawn too: a reader takes them as they are.
    static func table(_ seed: UInt64, _ random: inout TableRandom) throws -> DecisionTable {
        let table = try RandomInputs(seed: seed).compile()
        return table.with(header: table.header.with(
            suffixListNotKnown: random.chance(4),
            knownShed: random.chance(3),
            usualUploadsShed: random.chance(3)
        ))
    }

    static func eachFlow(
        _ count: Int,
        _ check: (UInt64, PolicyEvaluator, FlowKey, SignalFacts, inout TableRandom) throws -> Void
    ) throws {
        for seed in FuzzRun(defaultCount: count).seeds {
            var random = TableRandom(seed: seed ^ 0x5167_AA15)
            try eachFlow(of: PolicyEvaluator(table(seed, &random)), &random) { evaluator, flow, facts, random in
                try check(seed, evaluator, flow, facts, &random)
            }
        }
    }

    private static func eachFlow(
        of evaluator: PolicyEvaluator,
        _ random: inout TableRandom,
        _ check: (PolicyEvaluator, FlowKey, SignalFacts, inout TableRandom) throws -> Void
    ) rethrows {
        for _ in 0 ..< flowsPerTable {
            let flow = RandomFlow.flow(&random)
            try check(evaluator, flow, RandomFlow.facts(&random), &random)
        }
    }

    @Test func `the signals are what a plain reading of the table gives, and every signal is met and missed`() throws {
        var met: [SignalKind: Int] = [:]
        var newness: [Newness: Int] = [:]
        var flows = 0
        for seed in FuzzRun(defaultCount: 400).seeds {
            var random = TableRandom(seed: seed ^ 0x5167_AA15)
            let table = try Self.table(seed, &random)
            let reference = TableReference(table)
            Self.eachFlow(of: PolicyEvaluator(table), &random) { evaluator, flow, facts, _ in
                let signals = evaluator.signals(for: flow, facts: facts)
                let plain = reference.signals(for: flow, facts: facts)
                #expect(signals == plain, "seed \(seed): \(flow)")
                for kind in signals.kinds {
                    met[kind, default: 0] += 1
                }
                newness[signals.newForActor, default: 0] += 1
                flows += 1
            }
        }
        // A run chosen by hand may be too short to meet everything.
        guard flows >= 400 * Self.flowsPerTable else { return }
        for kind in SignalKind.allCases where kind != .sensitiveRead {
            let count = met[kind, default: 0]
            #expect(count > flows / 200 && count < flows, "\(kind): \(count) of \(flows)")
        }
        #expect(met[.sensitiveRead] == nil)
        for value in Newness.allCases {
            #expect(newness[value, default: 0] > flows / 50, "\(value)")
        }
    }

    @Test func `a name the program claims never lowers the score or takes a signal away`() throws {
        try Self.eachFlow(200) { seed, evaluator, flow, facts, random in
            let source: NameSource = random.pick([.tlsClientHello, .dnsAnswer])
            let more = (0 ... random.below(3)).map { _ in Fixture.name(RandomInputs.name(&random), source) }
            var claiming = flow
            claiming.destination = FlowDestination(
                names: flow.destination.given + more,
                remote: flow.destination.remote,
                direction: flow.destination.direction
            )
            let without = evaluator.signals(for: flow, facts: facts)
            let with = evaluator.signals(for: claiming, facts: facts)
            // What lowers the score may go: another server name takes it away.
            let raising = without.kinds.filter { $0.role != .lowers }
            #expect(Set(with.kinds).isSuperset(of: raising), "seed \(seed): \(claiming)")
            #expect(with.score >= without.score, "seed \(seed): \(claiming)")
        }
    }

    @Test func `the score is between its lowest and highest, and the order of the names kept changes nothing`() throws {
        try Self.eachFlow(100) { seed, evaluator, flow, facts, random in
            let signals = evaluator.signals(for: flow, facts: facts)
            #expect((SignalKind.lowersScore.points ... SignalKind.highestScore).contains(signals.score), "seed \(seed)")
            var reordered = flow
            reordered.destination = FlowDestination(
                names: random.shuffled(flow.destination.names) + flow.destination.seconds,
                remote: flow.destination.remote,
                direction: flow.destination.direction
            )
            #expect(evaluator.signals(for: reordered, facts: facts).kinds == signals.kinds, "seed \(seed): \(flow)")
        }
    }
}
