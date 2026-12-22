// SPDX-License-Identifier: Apache-2.0

// What a policy's own strings cost the decision table's string pool (`TablePoolBudget`). Both counts read the policy
// alone: no registry, no knowledge base and no public suffix list, so none of those can change what a policy costs once
// it was admitted. A property test holds each count to what compiling adds to the pool, to the byte.

extension Policy {
    /// What the scopes, rules and grants cost the pool: each actor they name, and each category, service, domain and
    /// host, once by kind and bytes. The pauses are counted apart (`Paused.tablePoolBytes`), so an actor that is paused
    /// and has a scope counts in both.
    var tablePoolBytes: Int {
        var strings = PolicyStrings()
        for scope in scopes {
            strings.others.formUnion(ActorName(scope.owner).strings)
            for list in ScopeList.allCases {
                for entry in scope.entries(list) {
                    strings.add(entry.target)
                }
            }
        }
        for rule in rules {
            strings.others.formUnion(SubjectName(rule.subject).actor?.strings ?? [])
            strings.add(rule.destination.target)
        }
        for grant in grants {
            strings.others.formUnion(GrantName(grant).subject.actor.strings)
            if case let .host(name) = grant.destination {
                strings.names.insert(name)
            }
        }
        return strings.cost
    }
}

extension Policy.Paused {
    /// What the paused actors cost the pool: an agent's key, or an app's team and signing identifier, once by kind and
    /// bytes. macOS and "all agents" name no string.
    var tablePoolBytes: Int {
        TablePoolBudget.cost(Set(actors.flatMap { ActorName($0).strings }))
    }
}

/// The strings a policy puts into the pool, each once.
private struct PolicyStrings {
    /// Domains and hosts, as the policy has them. The pool holds a name with its labels reversed, in as many bytes, and
    /// the same names are equal either way.
    var names: Set<DomainName> = []
    var others: Set<TableString> = []

    /// Adds the string an entry on this target puts into the pool from the policy, if any. An address and a block are
    /// held in the entry itself. The hosts of an agent's own model provider are the registry's strings, in its share.
    mutating func add(_ target: ScopeEntry.Target) {
        switch target {
        case let .category(key): others.insert(TableString(kind: .categoryKey, text: key.rawValue))
        case let .service(key): others.insert(TableString(kind: .serviceKey, text: key.rawValue))
        case let .domain(name), let .host(name): names.insert(name)
        case .address, .range, .anywhere, .ownModelProvider, .connectedServices: break
        }
    }

    /// What they cost the pool.
    var cost: Int {
        names.reduce(TablePoolBudget.cost(others)) {
            $0 + $1.host.untrustedBytes.count + TablePoolBudget.bytesPerString
        }
    }
}
