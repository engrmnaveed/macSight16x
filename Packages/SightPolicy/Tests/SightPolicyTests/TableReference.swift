// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightPolicy

/// A plain reading of a decision table from its records alone: what a table means, apart from how the evaluator looks
/// things up in it. The evaluator (M3-02) is held against it over random tables and flows: its signals
/// (`TableReference+Signals.swift`) and its decisions (`TableReference+Verdict.swift`).
///
/// Each entry is read back into a `ScopeEntry` and matched by the model's own matching, as its flags say: an entry
/// that tightens may match unconfirmed, and with bit 4 a name under the entry's domain, or under a class domain,
/// matches only unconfirmed (policy-engine §8.2). Categories and services match through every class domain and block
/// of their services, never through a shared domain, and only unconfirmed where a longer one is not theirs
/// (`TableReference+CarveOut.swift`).
struct TableReference {
    let table: DecisionTable

    /// Whether what lies beneath another's domain or block is carved out of an entry on a category or a service. Off
    /// only to compare with what a table would mean without that.
    let carvesOut: Bool

    /// One entry as the model states it, with its verdict and what it may match on.
    struct Entry {
        let entry: ScopeEntry
        let verdict: Verdict
        let underDomainUnconfirmed: Bool
    }

    let scopeLists: [[[Entry]]]
    let ruleEntries: [[Entry]]
    let readClasses: [Class]
    let heldGrants: [Grant]

    init(_ table: DecisionTable, carvesOut: Bool = true) {
        self.table = table
        self.carvesOut = carvesOut
        readClasses = table.classes.map { Class($0, in: table) }
        heldGrants = Self.grants(table)
        let lists = TableDecoding.lists(
            scopes: table.scopes,
            rules: table.rules,
            entries: TableDecoding.Entries(
                names: table.nameEntries,
                addresses: table.addressEntries,
                groups: table.groupEntries
            )
        )
        var read = lists.map { Self.entries($0, table) }
        let scopeCount = table.scopes.count * ScopeList.allCases.count
        ruleEntries = Array(read[scopeCount...])
        read.removeLast(read.count - scopeCount)
        scopeLists = stride(from: 0, to: read.count, by: ScopeList.allCases.count).map {
            Array(read[$0 ..< $0 + ScopeList.allCases.count])
        }
    }

    // MARK: Reading records

    static func text(_ table: DecisionTable, _ place: UInt32) -> String {
        String(bytes: table.pool.bytes(Int(place)), encoding: .ascii) ?? ""
    }

    static func domain(_ table: DecisionTable, _ place: UInt32) -> DomainName {
        try! DomainName(String(bytes: TableString.reversedLabels(table.pool.bytes(Int(place))), encoding: .ascii) ??
            "")
    }

    static func actor(_ table: DecisionTable, _ place: UInt32) -> ActorRef {
        let record = table.actors[Int(place)]
        return switch record.kind {
        case .agent: try! .agent(key: AgentKey(rawValue: text(table, record.first)))
        case .app: try! .app(signature: AppSignature(
                team: text(table, record.first),
                signingIdentifier: text(table, record.second)
            ))
        case .system: .system
        }
    }

    static func root(_ table: DecisionTable, _ root: TableRoot) -> SessionRoot {
        SessionRoot(
            process: root.process,
            agent: AgentKey(rawValue: text(table, table.actors[Int(root.agent)].first)),
            rule: root.rule
        )
    }

    static func range(_ block: TableBlock) -> AddressRange {
        try! AddressRange(prefix: block.prefix.internetAddress, length: block.length)
    }

    private static func grants(_ table: DecisionTable) -> [Grant] {
        table.grants.map { grant in
            let subject: Grant.Subject = switch grant.subject {
            case let .session(root): try! .session(root: Self.root(table, root))
            case let .actor(place): .actor(Self.actor(table, place))
            }
            let destination: Grant.Destination = switch grant.destination {
            case let .host(place): .host(Self.domain(table, place))
            case let .address(address): .address(address.internetAddress)
            }
            return try! Grant(
                id: GrantID(rawValue: grant.id),
                subject: subject,
                destination: destination,
                kind: grant.kind,
                issued: grant.issued,
                expires: grant.expires
            )
        }
    }

    private static func entries(_ list: TableDecoding.ListEntries, _ table: DecisionTable) -> [Entry] {
        var all: [Entry] = []
        for record in list.names {
            let name = domain(table, record.name)
            let target: ScopeEntry.Target = record.kind == .domain ? .domain(name) : .host(name)
            all.append(Entry(
                entry: entry(target, record.terms),
                verdict: record.terms.verdict,
                underDomainUnconfirmed: record.terms.underDomainUnconfirmed
            ))
        }
        for record in list.addresses {
            all.append(Entry(
                entry: entry(.range(range(record.block)), record.terms),
                verdict: record.terms.verdict,
                underDomainUnconfirmed: record.terms.underDomainUnconfirmed
            ))
        }
        for record in list.groups {
            let target: ScopeEntry.Target = switch record.kind {
            case .anywhere: .anywhere
            case .category: .category(try! CategoryKey(text(table, record.key)))
            case .service: .service(try! ServiceKey(text(table, record.key)))
            }
            all.append(Entry(
                entry: entry(target, record.terms),
                verdict: record.terms.verdict,
                underDomainUnconfirmed: record.terms.underDomainUnconfirmed
            ))
        }
        return all
    }

    private static func entry(_ target: ScopeEntry.Target, _ terms: TableEntryTerms) -> ScopeEntry {
        ScopeEntry(target, ports: terms.ports, direction: terms.direction)
    }

    // MARK: Matching

    /// What a match of one entry rests on, as its record and the carve-outs say it may match.
    func basis(_ item: Entry, _ destination: FlowDestination) -> MatchBasis? {
        let basis = uncarvedBasis(item, destination)
        guard carvesOut, basis == .confirmed, !isOwn(item, destination) else { return basis }
        return item.verdict == .pass ? nil : .unconfirmed
    }

    private func uncarvedBasis(_ item: Entry, _ destination: FlowDestination) -> MatchBasis? {
        let effect = EntryEffect(item.verdict)
        guard item.underDomainUnconfirmed else {
            return item.entry.match(
                destination,
                effect: effect,
                agent: nil,
                expansion: TableClassExpansion(table: table, form: .all)
            )
        }
        // The name itself, and an address, match as usual; a name under the domain only unconfirmed.
        let exact: MatchBasis?
        let under: MatchBasis?
        switch item.entry.target {
        case let .domain(name):
            var host = item.entry
            host.target = .host(name)
            exact = host.match(
                destination,
                effect: effect,
                agent: nil,
                expansion: TableClassExpansion(table: table, form: .all)
            )
            under = item.entry.match(
                destination,
                effect: effect,
                agent: nil,
                expansion: TableClassExpansion(table: table, form: .all)
            )
        default:
            exact = item.entry.match(
                destination,
                effect: effect,
                agent: nil,
                expansion: TableClassExpansion(table: table, form: .exactDomainsAndBlocks)
            )
            under = item.entry.match(
                destination,
                effect: effect,
                agent: nil,
                expansion: TableClassExpansion(table: table, form: .domainsOnly)
            )
        }
        if exact == .confirmed {
            return .confirmed
        }
        return exact != nil || under != nil ? .unconfirmed : nil
    }

    /// What the strongest match of a list's or a rule's entries rests on.
    func strongest(_ list: [Entry], _ destination: FlowDestination) -> MatchBasis? {
        list.compactMap { basis($0, destination) }.max()
    }
}

/// The classes of the services an entry for a category or a service stands for, as patterns: every domain that
/// is not shared, as a domain or as an exact host, and every block unless only domains are asked for.
struct TableClassExpansion: TargetExpansion {
    enum Form {
        case all
        case exactDomainsAndBlocks
        case domainsOnly
    }

    let table: DecisionTable
    let form: Form

    private func patterns(where test: (TableService) -> Bool) -> [DestinationPattern] {
        table.classes.compactMap { item in
            guard test(table.services[Int(item.service)]) else { return nil }
            switch item.pattern {
            case let .name(place, shared):
                guard !shared else { return nil }
                let name = TableReference.domain(table, place)
                return form == .exactDomainsAndBlocks ? .host(name) : .domain(name)
            case let .block(block):
                return form == .domainsOnly ? nil : .range(TableReference.range(block))
            }
        }
    }

    func patterns(forCategory category: CategoryKey) -> [DestinationPattern] {
        patterns { TableReference.text(table, $0.category) == category.rawValue }
    }

    func patterns(forService service: ServiceKey) -> [DestinationPattern] {
        patterns { TableReference.text(table, $0.key) == service.rawValue }
    }

    func modelProviderPatterns(forAgent _: AgentKey) -> [DestinationPattern] {
        []
    }

    func connectedServicePatterns(forAgent _: AgentKey) -> [DestinationPattern] {
        []
    }
}
