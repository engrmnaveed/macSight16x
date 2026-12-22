// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightNet
@testable import SightPolicy

/// An app update that brings a public suffix list with more suffixes than the one a policy was saved under (M3-22).
enum SuffixUpdate {
    /// A small list with these private suffixes beside `co.uk` and `com`.
    static func list(_ suffixes: [String]) -> PublicSuffixList {
        let lines = ["// ===BEGIN ICANN DOMAINS===", "com", "uk", "co.uk", "// ===END ICANN DOMAINS===", ""]
            + ["// ===BEGIN PRIVATE DOMAINS==="] + suffixes + ["// ===END PRIVATE DOMAINS==="]
        return PublicSuffixList(checkedBytes: lines.flatMap { Array(($0 + "\n").utf8) })
    }

    static func compiler(
        _ suffixes: PublicSuffixList,
        classes: DestinationClasses = .none
    ) -> PolicyCompiler {
        PolicyCompiler(registry: TableFixture.registry, classes: classes, suffixes: suffixes)
    }

    /// The list the policy was saved under, and the one after it, which makes `hosting.example` a suffix.
    static let before = compiler(list([]))
    static let after = compiler(list(["hosting.example"]))
    static let domain = Fixture.domain("hosting.example")

    /// Every place a policy can hold an entry on a domain, for every kind of actor and subject: a scope's three lists,
    /// for an agent by default and in a project, an app and macOS, and a rule of each verdict for each kind of subject,
    /// each with and without ports and in both directions.
    static func everywhere(_ domain: DomainName) -> Policy {
        let entries = [
            ScopeEntry(.domain(domain)),
            ScopeEntry(.domain(domain), ports: PortRange(443)),
            ScopeEntry(.domain(domain), direction: .inbound),
        ]
        let owners: [(owner: ActorRef, project: ProjectID?)] = [
            (Fixture.agentActor, nil), (Fixture.agentActor, Fixture.project), (TableFixture.appActor, nil),
            (.system, nil),
        ]
        let scopes = owners.enumerated().map { place, whose in
            var scope = CompileCase.scope(
                place,
                owner: whose.owner,
                project: whose.project,
                mayReach: entries,
                never: entries
            )
            scope.alwaysAsk = entries
            return scope
        }
        let subjects: [RuleSubject] = [
            Fixture.sessionSubject, Fixture.projectSubject, .actor(Fixture.agentActor), .actor(TableFixture.appActor),
            .actor(.system), .everyone,
        ]
        var rules: [Rule] = []
        for subject in subjects {
            for verdict in Verdict.allCases {
                for entry in entries {
                    let id = TableFixture.ruleID(rules.count)
                    rules.append(Rule(id: id, subject: subject, destination: entry, verdict: verdict))
                }
            }
        }
        return CompileCase.policy(scopes: scopes, rules: rules)
    }

    /// The policy without the entries that let flows through on these domains, and without such rules.
    static func withoutPassing(_ policy: Policy, on suffixes: Set<DomainName>) -> Policy {
        func isOnSuffix(_ entry: ScopeEntry) -> Bool {
            guard case let .domain(name) = entry.target else { return false }
            return suffixes.contains(name)
        }
        var policy = policy
        for place in policy.scopes.indices {
            policy.scopes[place].mayReach.removeAll(where: isOnSuffix)
        }
        policy.rules.removeAll { $0.verdict == .pass && isOnSuffix($0.destination) }
        return policy
    }

    /// Every domain a policy has an entry on.
    static func domains(_ policy: Policy) -> Set<DomainName> {
        let entries = policy.scopes.flatMap { scope in ScopeList.allCases.flatMap(scope.entries) }
            + policy.rules.map(\.destination)
        return Set(entries.compactMap { entry in
            guard case let .domain(name) = entry.target else { return nil }
            return name
        })
    }
}
