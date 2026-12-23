// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightNet
@testable import SightPolicy

extension RandomInputs {
    /// Blocks that nest, around the addresses random flows go to.
    private static let nestedBlocks = [
        "192.0.2.0/24", "192.0.2.0/25", "192.0.2.64/26", "192.0.2.96/28", "198.51.100.0/24", "198.51.100.128/25",
        "2001:db8::/32", "2001:db8:0:1::/64", "2001:db8:0:1::/120",
    ]

    /// The same inputs with a knowledge base whose domains and blocks nest nearly everywhere a random flow goes, and
    /// with entries on its services and categories in every scope and in half of the rules, mostly in Guard. Few of the
    /// random knowledge bases nest where a random policy names a service, so few decisions turn on it otherwise.
    func nested(_ random: inout TableRandom) -> RandomInputs {
        let services = Self.nestedServices(&random)
        let groups = services.map { ScopeEntry.Target.service($0.key) } + services.map { .category($0.category) }
        return RandomInputs(
            policy: policy(naming: groups, &random),
            classes: try! DestinationClasses(identity: classes.identity, services: services),
            sessions: sessions,
            history: history
        )
    }

    private static func nestedServices(_ random: inout TableRandom) -> [DestinationClasses.Service] {
        var names = Self.labels.map { "\($0).example" }
        for label in Self.labels {
            names += Self.labels.filter { _ in random.chance(6) }.map { "\($0).\(label).example" }
        }
        var domains = Array(repeating: [String](), count: 8)
        var shared = domains
        var blocks = domains
        for name in names {
            if random.chance(5) {
                shared[random.below(shared.count)].append(name)
            } else {
                domains[random.below(domains.count)].append(name)
            }
        }
        for block in Self.nestedBlocks {
            blocks[random.below(blocks.count)].append(block)
        }
        return domains.indices.filter { !(domains[$0] + shared[$0] + blocks[$0]).isEmpty }.map { place in
            TableFixture.service(
                "service-\(place)",
                random.pick(Self.categories),
                domains: domains[place],
                shared: shared[place],
                blocks: blocks[place]
            )
        }
    }

    private func policy(naming groups: [ScopeEntry.Target], _ random: inout TableRandom) -> Policy {
        var policy = policy
        policy.mode = random.pick([.guard, .guard, .guard, .lockdown, .watch])
        // Every agent has a scope, so that something can be let through by one.
        for (index, agent) in Self.agents.enumerated() {
            let owner = try! ActorRef.agent(key: agent)
            guard !policy.scopes.contains(where: { $0.owner == owner && $0.project == nil }) else { continue }
            policy.scopes.append(DecisionCase.scope(0xC00 + index, owner: owner))
        }
        policy.scopes = policy.scopes.map { scope in
            var scope = scope
            scope.mayReach += (0 ..< 4).map { _ in ScopeEntry(random.pick(groups)) }
            if random.chance(2) {
                scope.alwaysAsk.append(ScopeEntry(random.pick(groups)))
            }
            if random.chance(4) {
                scope.never.append(ScopeEntry(random.pick(groups)))
            }
            return scope
        }
        policy.rules = policy.rules.map { rule in
            guard random.chance(2) else { return rule }
            let entry = ScopeEntry(random.pick(groups))
            return Rule(id: rule.id, subject: rule.subject, destination: entry, verdict: rule.verdict)
        }
        return policy
    }

    /// An outbound flow's destination that is, or is under, a domain with another above it, bound to an address of the
    /// blocks.
    func nestedDestination(_ random: inout TableRandom) -> FlowDestination {
        let listed = classes.services.flatMap { $0.domains + $0.sharedDomains }.filter { $0.host.labelCount > 2 }
        let name = random.pick(listed).text
        return Fixture.destination(
            [Fixture.name(random.chance(2) ? name : "x.\(name)")],
            address: Self.address(&random)
        )
    }
}
