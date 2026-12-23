// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy
import Testing

/// Over random knowledge base files and random policies on their services, categories and names, no flow gets a looser
/// verdict with the public suffix list not read than with the list known.
///
/// The policies name no public suffix: with the list known, an entry that lets flows through on one is left out, and
/// with the list not known it is held as an exact host (policy-engine §8.2, §8.3). There is no history, grant or
/// session, and no score, so this holds what entries match and not a whole decision of the evaluator (M3-02).
@Suite("Verdicts with the suffix list not known against the list known")
struct SuffixListNotKnownPropertyTests {
    typealias RandomFile = DestinationClassesPropertyTests.RandomFile

    /// Draws policies and flows for one file.
    struct Draw {
        var random: TableRandom
        let file: RandomFile

        /// The file's names and those around them that a policy may name in an entry that lets flows through.
        let names: [String]

        init(seed: UInt64, file: RandomFile) {
            random = TableRandom(seed: seed ^ 0x5CA1_AB1E)
            self.file = file
            names = file.probes.filter { name in
                guard (try? DomainName(name)) != nil else { return false }
                return TableFixture.suffixes.registrableDomain(
                    of: TableFixture.observed(name),
                    in: .icannAndPrivate
                ) != .none
            }
        }

        mutating func entry() -> ScopeEntry {
            let service = random.pick(file.services)
            let target: ScopeEntry.Target = switch random.below(8) {
            case 0 ... 2: .service(try! ServiceKey(service.key))
            case 3 ... 4: .category(CategoryKey(service.category))
            case 5: .domain(Fixture.domain(random.pick(names)))
            case 6: .host(Fixture.domain(random.pick(names)))
            default: .anywhere
            }
            return ScopeEntry(target, ports: random.chance(4) ? PortRange(443) : nil)
        }

        mutating func entries(_ most: Int) -> [ScopeEntry] {
            (0 ..< random.below(most + 1)).map { _ in entry() }
        }

        mutating func policy() -> Policy {
            var scope = CompileCase.scope(1, mayReach: entries(3), never: entries(2))
            scope.alwaysAsk = entries(2)
            scope.onNew = random.pick(OnNew.allCases)
            let rules = (0 ..< random.below(4)).map { index in
                Rule(
                    id: TableFixture.ruleID(index),
                    subject: random.chance(2) ? .everyone : .actor(Fixture.agentActor),
                    destination: entry(),
                    verdict: random.pick(Verdict.allCases)
                )
            }
            var policy = CompileCase.policy(scopes: random.chance(8) ? [] : [scope], rules: rules)
            policy.mode = random.pick([.guard, .guard, .guard, .lockdown, .watch])
            return policy
        }

        /// One name or two, each given by the flow itself or only by the program, on a port that is known or not 443.
        mutating func destination() -> FlowDestination {
            let names = (0 ... random.below(2)).map { _ in
                Fixture.name(random.pick(file.probes), random.chance(3) ? .tlsClientHello : .flow)
            }
            return Fixture.destination(names, port: random.chance(5) ? 8443 : 443)
        }
    }

    static func namesGroupsOnly(_ policy: Policy) -> Bool {
        let entries = policy.scopes.flatMap { $0.never + $0.alwaysAsk + $0.mayReach } + policy.rules.map(\.destination)
        return entries.allSatisfy { entry in
            switch entry.target {
            case .category, .service: true
            default: false
            }
        }
    }

    @Test func `no verdict is looser with the list not read than with it known`() throws {
        var stricter = 0
        var stopsThroughAGroup = 0
        var passesThroughAGroup = 0
        for seed in FuzzRun(defaultCount: 150).seeds {
            guard let file = RandomFile(seed: seed) else { continue }
            var draw = Draw(seed: seed, file: file)
            let known = try KnowledgeBaseFixture.compiler(file.services)
            let notKnown = try KnowledgeBaseFixture.compiler(file.services, suffixes: .notRead)
            for turn in 0 ..< 6 {
                let policy = draw.policy()
                let withList = try TableReference(known.compile(policy))
                let without = try TableReference(notKnown.compile(policy))
                // A policy where only an entry on a category or a service can stop a flow or let it through.
                let showsGroups = Self.namesGroupsOnly(policy) && policy.mode == .guard
                    && policy.scopes.first?.onNew == .note
                for _ in 0 ..< 12 {
                    let flow = TableReference.Flow(actor: Fixture.agentActor, destination: draw.destination())
                    let one = without.verdict(flow)
                    let other = withList.verdict(flow)
                    #expect(
                        one.rank >= other.rank,
                        "seed \(seed), policy \(turn): \(one) with the list not read, \(other) with it known"
                    )
                    stricter += one.rank > other.rank ? 1 : 0
                    if showsGroups {
                        stopsThroughAGroup += one == .stop ? 1 : 0
                        passesThroughAGroup += one == .pass ? 1 : 0
                    }
                }
            }
        }
        // The runs reach what they are for: a verdict that is stricter without the list, and an entry on a category or
        // a service that stops, and one that lets through, while the list is not known.
        #expect(stricter > 0 && stopsThroughAGroup > 0 && passesThroughAGroup > 0)
    }
}
