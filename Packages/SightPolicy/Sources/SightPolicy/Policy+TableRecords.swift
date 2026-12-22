// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

// What a policy takes of the decision table's sections and of its 4 MiB (`TableBudget`). Like the pool's counts
// (`Policy+TablePool.swift`), these read the policy alone, so no registry, knowledge base or suffix list can change
// them once the policy was admitted. A property test holds them to what compiling adds.

extension Policy {
    /// The most records of each section, the string pool apart, that the scopes, rules and grants can compile to with
    /// any registry, knowledge base and suffix list. It is what they do compile to, except that an agent's own model
    /// provider counts as the most hosts a registry entry may list, and an entry on a public suffix counts though it is
    /// left out.
    var mostTableRecords: [TableSection: Int] {
        var records = EntryCounts()
        for scope in scopes {
            for list in ScopeList.allCases {
                records.add(scope.entries(list), verdict: list.verdict, agent: scope.owner.agent)
            }
        }
        for rule in rules {
            records.add([rule.destination], verdict: rule.verdict, agent: rule.subject.agent)
        }
        var actors = Set(scopes.map { ActorName($0.owner) })
        actors.formUnion(rules.compactMap { SubjectName($0.subject).actor })
        actors.formUnion(grants.map { GrantName($0).subject.actor })
        return [
            .actors: actors.count,
            .scopes: scopes.count,
            .nameEntries: records.names,
            .addressEntries: records.addresses,
            .groupEntries: records.groups,
            .rules: rules.count,
            .grants: grants.count,
        ]
    }

    /// Refuses scopes, rules and grants past their shares of a section, of the string pool or of the 4 MiB.
    func checkShares() throws(CompileRefusal) {
        let records = mostTableRecords
        for section in TableSection.allCases {
            let count = records[section, default: 0]
            let limit = TableBudget.mostInPolicy(section)
            guard count <= limit else { throw .tooManyInPolicy(section, count: count, limit: limit) }
        }
        let strings = tablePoolBytes
        guard strings <= TablePoolBudget.policyBytes else { throw .policyTooCostlyForTable(bytes: strings) }
        let bytes = strings + TableBudget.bytes { records[$0, default: 0] }
        guard bytes <= TableBudget.policyBytes else { throw .policyTooLargeForTable(bytes: bytes) }
    }
}

extension Policy.Paused {
    /// Refuses more actors paused one by one than their share of the table, or that cost more than their share of the
    /// string pool. Pausing every agent at once is in no share.
    func checkShares() throws(CompileRefusal) {
        let count = Set(actors.map(ActorName.init)).count
        guard count <= TableBudget.pausedActors else {
            throw .tooManyPausedActors(count: count, limit: TableBudget.pausedActors)
        }
        let strings = tablePoolBytes
        guard strings <= TablePoolBudget.pausesBytes else { throw .pausesTooCostlyForTable(bytes: strings) }
    }
}

/// Counts the entries lists compile to, each once within its list, as `TableBuilder` does.
private struct EntryCounts {
    /// An entry on a domain or a host. The name is the policy's own, not the pool's copy with its labels reversed: the
    /// same names are equal either way, and a full policy has over a hundred thousand.
    struct Named: Hashable {
        let name: DomainName
        let kind: TableNameEntry.Kind
        let terms: TableEntryTerms
    }

    var names = 0
    var addresses = 0
    var groups = 0

    mutating func add(_ list: [ScopeEntry], verdict: Verdict, agent: AgentKey?) {
        var named: Set<Named> = []
        var others: Set<EntryName> = []
        var modelProviders: Set<TableEntryTerms> = []
        for entry in list {
            let terms = TableEntryTerms(
                verdict: verdict,
                direction: entry.direction,
                ports: entry.ports,
                underDomainUnconfirmed: false
            )
            switch EntryForm(entry.target) {
            case let .domain(name): named.insert(Named(name: name, kind: .domain, terms: terms))
            case let .host(name): named.insert(Named(name: name, kind: .host, terms: terms))
            case let .other(target): others.insert(EntryName(target: target, terms: terms))
            case .modelProvider: modelProviders.insert(terms)
            case .nothing: break
            }
        }
        // Every other entry is a block of addresses or a group: `EntryForm` gives names apart.
        let blocks = others.count { entry in
            switch entry.target {
            case .block: true
            case .name, .group: false
            }
        }
        names += named.count
        addresses += blocks
        groups += others.count - blocks
        // An owner or a subject that is no agent has no model provider, whatever the registry says.
        if agent != nil {
            names += modelProviders.count * RegistryLimits.modelHosts
        }
    }
}
