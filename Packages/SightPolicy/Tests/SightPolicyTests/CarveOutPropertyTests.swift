// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Reading a category or a service by the closest domain above a name, and the closest block around an address, never
/// makes a verdict looser than reading it by any of them (policy-engine §8.2). What a table would give without that is
/// read by the plain evaluator, which can leave it out.
@Suite("Carve-outs: properties")
struct CarveOutPropertyTests {
    /// The same flow, decided by the evaluator, and by the plain reading with the carve-outs and without them.
    struct Compared {
        let evaluator: PolicyEvaluator
        let plain: TableReference
        let uncarved: TableReference

        init(_ table: DecisionTable) {
            evaluator = PolicyEvaluator(table)
            plain = TableReference(table)
            uncarved = TableReference(table, carvesOut: false)
        }

        /// Decides one flow, checks it, and gives the decision and what it would be without the carve-outs.
        func decide(
            _ flow: FlowKey,
            _ facts: SignalFacts,
            at moment: EvaluationMoment,
            _ label: String
        ) -> (decision: Decision, without: Decision) {
            let signals = evaluator.signals(for: flow, facts: facts)
            let decision = evaluator.decide(flow, signals, at: moment)
            let plain = plain.decide(flow, signals, at: moment)
            let without = uncarved.decide(flow, signals, at: moment)
            #expect(decision == plain, "\(label): \(decision.summary), and by the reference \(plain.summary): \(flow)")
            #expect(
                !without.verdict.isStricter(than: decision.verdict),
                "\(label): \(decision.summary), and \(without.summary) without the carve-outs: \(flow)"
            )
            return (decision, without)
        }
    }

    // MARK: Nested files

    /// A class domain that is another service's, or shared, and lies beneath a service's own domain.
    struct Nested {
        let name: String
        let outer: DestinationClasses.Service

        static func all(in services: [DestinationClasses.Service]) -> [Nested] {
            services.flatMap { outer in
                services.flatMap { inner in
                    (inner.key == outer.key ? inner.sharedDomains : inner.domains + inner.sharedDomains)
                        .filter { name in outer.domains.contains { name.host.isWithin($0.host) } }
                        .map { Nested(name: $0.text, outer: outer) }
                }
            }
        }
    }

    /// A file that the knowledge base's reader accepts, with domains that nest across services, two of them of one
    /// category in some; policies mostly on its services and categories; and blocks that nest, which no file has yet
    /// (schema 1), given to its services by hand. `nil` for a file where none nest.
    struct World {
        static let blocks = [
            "198.51.100.0/24", "198.51.100.0/26", "198.51.100.32/27", "198.51.100.40/29", "2001:db8:aa::/48",
            "2001:db8:aa:1::/64",
        ]
        /// One in each of those with none closer, and one in none.
        static let addresses = [
            "198.51.100.200", "198.51.100.1", "198.51.100.60", "198.51.100.41", "2001:db8:aa::1", "2001:db8:aa:1::1",
            inNoBlock,
        ]
        static let inNoBlock = "203.0.113.7"

        let classes: DestinationClasses
        let nested: [Nested]
        var draw: SuffixListNotKnownPropertyTests.Draw

        init?(seed: UInt64) throws {
            guard let file = DestinationClassesPropertyTests.RandomFile(seed: seed) else { return nil }
            let read = try KnowledgeBaseFixture.classes(file.services)
            nested = Nested.all(in: read.services)
            guard !nested.isEmpty else { return nil }
            var draw = SuffixListNotKnownPropertyTests.Draw(seed: seed, file: file)
            // Each block is one service's.
            let owners = Self.blocks.map { _ in draw.random.below(read.services.count) }
            self.draw = draw
            classes = try DestinationClasses(
                identity: read.identity,
                services: read.services.enumerated().map { place, service in
                    try DestinationClasses.Service(
                        key: service.key,
                        category: service.category,
                        domains: service.domains,
                        sharedDomains: service.sharedDomains,
                        blocks: zip(Self.blocks, owners).filter { $0.1 == place }.map { Address.range($0.0) }
                    )
                }
            )
        }

        func compiler(_ suffixes: PublicSuffixList) -> PolicyCompiler {
            PolicyCompiler(registry: TableFixture.registry, classes: classes, suffixes: suffixes)
        }

        /// A policy on the file, half of the time with an entry more on a service, or its category, that another's
        /// domain lies beneath.
        mutating func policy() -> Policy {
            var policy = draw.policy()
            guard !policy.scopes.isEmpty, draw.random.chance(2) else { return policy }
            let outer = draw.random.pick(nested).outer
            let entry = ScopeEntry(draw.random.chance(3) ? .category(outer.category) : .service(outer.key))
            switch draw.random.below(4) {
            case 0: policy.scopes[0].never.append(entry)
            case 1: policy.scopes[0].alwaysAsk.append(entry)
            default: policy.scopes[0].mayReach.append(entry)
            }
            return policy
        }

        /// Names of the file and around them, at an address of one of the blocks or of none. Of three, one is a name
        /// beneath another service's domain where only the name can tell, at an address in no block.
        mutating func destination() -> FlowDestination {
            if draw.random.chance(3) {
                let name = draw.random.pick(nested).name
                return Fixture.destination(
                    [Fixture.name(draw.random.chance(2) ? name : "customer.\(name)")],
                    address: Address.any(Self.inNoBlock)
                )
            }
            let named = draw.destination()
            let address = Address.any(draw.random.pick(Self.addresses))
            return FlowDestination(
                names: draw.random.chance(4) ? [] : named.names,
                remote: .known(Endpoint(address: address, port: draw.random.pick([443, 443, 8443]))),
                direction: named.direction
            )
        }
    }

    /// Four policies on each file that nests, about one seed in three, with the suffix list known and not read, and
    /// twelve flows to each. Gives the number of files.
    static func eachPolicy(
        _ check: (Policy, PolicyCompiler, [FlowDestination], String) throws -> Void
    ) throws -> Int {
        var files = 0
        for seed in FuzzRun(defaultCount: 150).seeds {
            guard var world = try World(seed: seed) else { continue }
            files += 1
            for (which, list) in DestinationClassesPropertyTests.lists {
                for turn in 0 ..< 4 {
                    let policy = world.policy()
                    let destinations = (0 ..< 12).map { _ in world.destination() }
                    try check(policy, world.compiler(list), destinations, "seed \(seed), \(which), policy \(turn)")
                }
            }
        }
        return files
    }

    /// Whether only a name can say whose the destination is.
    static func isByName(_ destination: FlowDestination) -> Bool {
        !destination.names.isEmpty && destination.address == PolicyAddress(Address.any(World.inNoBlock))
    }

    static let session = DecisionCase.session()
    static let moment = EvaluationMoment(time: DecisionCase.now)

    @Test func `over nested knowledge bases no verdict is looser than without the carve-outs`() throws {
        var byName = 0
        var byBlock = 0
        let files = try Self.eachPolicy { policy, compiler, destinations, label in
            let compared = try Compared(compiler.compile(policy, sessions: [Self.session]))
            for destination in destinations {
                let flow = SignalCase.flow(destination, from: .session(Self.session))
                let (decision, without) = compared.decide(flow, SignalCase.quiet, at: Self.moment, label)
                guard decision.verdict.isStricter(than: without.verdict) else { continue }
                byName += Self.isByName(destination) ? 1 : 0
                byBlock += destination.names.isEmpty ? 1 : 0
            }
        }
        // Verdicts that the carve-outs made stricter, by the name alone and by the address alone.
        #expect(byName > files && byBlock > files / 4, "\(byName) and \(byBlock) in \(files) files")
    }

    // MARK: Whole decisions

    /// Sessions inside others, grants, pauses, history and every mode, with a knowledge base that nests all over.
    @Test func `over random policies no decision is looser than without the carve-outs`() throws {
        var flows = 0
        var stricter = 0
        var outer = 0
        var byAddress = 0
        for seed in FuzzRun(defaultCount: 100).seeds {
            var drawn = try RandomDecision(seed: seed)
            var random = TableRandom(seed: seed ^ 0xCA12_7E0F)
            let inputs = drawn.inputs.nested(&random)
            let compared = try Compared(inputs.compile(suffixes: drawn.suffixes))
            for _ in 0 ..< DecisionPropertyTests.flowsPerTable {
                var asked = drawn.asked()
                if random.chance(2) {
                    asked.flow.destination = inputs.nestedDestination(&random)
                }
                let (decision, without) = compared.decide(asked.flow, asked.facts, at: asked.moment, "seed \(seed)")
                flows += 1
                guard decision.verdict.isStricter(than: without.verdict) else { continue }
                stricter += 1
                outer += decision.outer == nil ? 0 : 1
                byAddress += asked.flow.destination.names.isEmpty ? 1 : 0
            }
        }
        #expect(
            stricter > flows / 100 && outer > 0 && byAddress > 0,
            "of \(flows): \(stricter) stricter, \(outer) of them by an outer session, \(byAddress) by the address"
        )
    }

    // MARK: The two readers of a policy

    /// The review queue reads the policy itself and the filter reads its table (policy-engine §9). For the same flow
    /// both must say the same, and above all whether it is let through already: an item that the queue takes for let
    /// through offers no way to let it through.
    ///
    /// The queue leaves the signals out, so the evaluator is given some that add up to a Note, for a destination not
    /// known to have been reached.
    @Test func `the review queue and the evaluator read every entry alike over nested knowledge bases`() throws {
        var letThrough = 0
        var byName = 0
        var byBlock = 0
        let signals = DecisionCase.signals(score: 5, newForActor: .notKnown)
        let files = try Self.eachPolicy { policy, compiler, destinations, label in
            let context = ReviewContext(moment: Self.moment.time, sessions: [Self.session], compiler: compiler)
            let reading = PolicyReading(policy, context)
            let compared = try Compared(compiler.compile(policy, sessions: [Self.session]))
            for destination in destinations {
                let key = SignalCase.flow(destination, from: .session(Self.session))
                let flow = reading.flow(key.actor, to: destination)
                let said = "\(label): \(destination)"

                let decision = compared.evaluator.decide(key, signals, at: Self.moment)
                let answer = reading.answer(for: flow.own, destination, in: policy.mode, withGrants: true)
                #expect(answer.verdict == decision.verdict, "\(said): \(decision.summary), and the queue \(answer)")

                // What lets a flow through is asked as in Guard where the mode is Watch.
                let passes = (decision.inGuard?.verdict ?? decision.verdict) == .pass
                let isLetThrough = reading.standing(of: .addToScope, for: flow) == .inEffect
                #expect(isLetThrough == passes, "\(said): \(decision.summary)")
                letThrough += passes ? 1 : 0
                let without = compared.uncarved.decide(key, signals, at: Self.moment)
                guard !passes, (without.inGuard?.verdict ?? without.verdict) == .pass else { continue }
                byName += Self.isByName(destination) ? 1 : 0
                byBlock += destination.names.isEmpty ? 1 : 0
            }
        }
        // Flows that pass, and flows that only the carve-outs keep from it, by the name alone and by the address alone.
        #expect(letThrough > files, "\(letThrough) in \(files) files")
        #expect(byName > files && byBlock > files / 4, "\(byName) and \(byBlock) in \(files) files")
    }
}
