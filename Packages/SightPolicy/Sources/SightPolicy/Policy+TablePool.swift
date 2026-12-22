// SPDX-License-Identifier: Apache-2.0

// What a policy's own strings cost the decision table's string pool (`TablePoolBudget`). Both counts read the policy
// alone: no registry, no knowledge base and no public suffix list, so none of those can change what a policy costs once
// it was admitted. A property test holds each count to what compiling adds to the pool, to the byte.

extension Policy {
    /// What the scopes, rules and grants cost the pool: each actor they name, and each category, service, domain and
    /// host, once by kind and bytes. The pauses are counted apart (`Paused.tablePoolBytes`), so an actor that is paused
    /// and has a scope counts in both.
    var tablePoolBytes: Int {
        var strings: Set<TableString> = []
        for scope in scopes {
            strings.formUnion(ActorName(scope.owner).strings)
            for list in ScopeList.allCases {
                strings.formUnion(scope.entries(list).compactMap(\.target.poolString))
            }
        }
        for rule in rules {
            strings.formUnion(SubjectName(rule.subject).actor?.strings ?? [])
            strings.formUnion([rule.destination.target.poolString].compactMap(\.self))
        }
        for grant in grants.map(GrantName.init) {
            strings.formUnion(grant.subject.actor.strings)
            if case let .host(name) = grant.destination {
                strings.insert(TableString(name: name))
            }
        }
        return TablePoolBudget.cost(strings)
    }
}

extension Policy.Paused {
    /// What the paused actors cost the pool: an agent's key, or an app's team and signing identifier, once by kind and
    /// bytes. macOS and "all agents" name no string.
    var tablePoolBytes: Int {
        TablePoolBudget.cost(Set(actors.flatMap { ActorName($0).strings }))
    }
}

private extension ScopeEntry.Target {
    /// The string an entry on this target puts into the pool from the policy, if any. An address and a block are held
    /// in the entry itself. The hosts of an agent's own model provider are the registry's strings, in its share.
    var poolString: TableString? {
        switch self {
        case let .category(key): TableString(kind: .categoryKey, text: key.rawValue)
        case let .service(key): TableString(kind: .serviceKey, text: key.rawValue)
        case let .domain(name), let .host(name): TableString(name: name.host)
        case .address, .range, .anywhere, .ownModelProvider, .connectedServices: nil
        }
    }
}
