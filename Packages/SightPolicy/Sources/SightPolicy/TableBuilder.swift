// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Collects a table's records by name (`TableNames.swift`), then numbers the strings and actors and sorts every
/// section into its one order. Nothing here depends on the order the policy lists things in.
struct TableBuilder {
    var scopes: [ScopeName] = []
    var rules: [RuleName] = []
    var grants: [GrantName] = []
    var services: [ServiceName] = []
    var classes: [ClassName] = []
    var sessions: [SessionName] = []
    var known: Set<KnownName> = []
    var usualUpload: [ActorName: UInt64] = [:]
    var paused: Set<ActorName> = []

    /// Numbers the strings and actors, builds every record and sorts every section.
    func build(header: TableHeader) -> DecisionTable {
        let numbering = TableNumbering(strings: collectStrings(), actors: collectActors())
        let services = services.map(numbering.service).sorted { $0.order < $1.order }
        var servicePlace: [UInt32: UInt32] = [:]
        for (index, service) in services.enumerated() {
            servicePlace[service.key] = UInt32(index)
        }
        let classes = classes.map { numbering.serviceClass($0, servicePlace: servicePlace) }
            .sorted { $0.order < $1.order }

        // Entries follow the scopes in their order, then the rules in theirs.
        var entries = EntrySections()
        let scopes = scopes.map { ($0, numbering.scope($0, lists: [])) }.sorted { $0.1.order < $1.1.order }
            .map { name, _ in
                numbering.scope(name, lists: name.lists.map { entries.add($0, numbering: numbering) })
            }
        let rules = rules.map { ($0, numbering.rule($0, counts: TableCounts())) }.sorted { $0.1.order < $1.1.order }
            .map { name, _ in numbering.rule(name, counts: entries.add(name.entries, numbering: numbering)) }

        return DecisionTable(
            header: header,
            strings: numbering.strings,
            actors: numbering.actors,
            services: services,
            classes: classes,
            scopes: scopes,
            nameEntries: entries.names,
            addressEntries: entries.addresses,
            groupEntries: entries.groups,
            rules: rules,
            grants: grants.map(numbering.grant).sorted { $0.order < $1.order },
            sessions: sessions.map(numbering.session).sorted { $0.order < $1.order },
            known: known.map(numbering.known).sorted { $0.order < $1.order },
            usualUpload: usualUpload.map { TableUsualUpload(actor: numbering.actor($0.key), bytes: $0.value) }
                .sorted { $0.order < $1.order },
            paused: paused.map(numbering.actor).sorted()
        )
    }

    /// Every string a record names.
    private func collectStrings() -> Set<TableString> {
        var strings = Set(collectActors().flatMap(\.strings))
        for list in scopes.flatMap(\.lists) + rules.map(\.entries) {
            strings.formUnion(list.compactMap(\.string))
        }
        for grant in grants {
            if case let .host(name) = grant.destination {
                strings.insert(TableString(name: name))
            }
        }
        for service in services {
            strings.formUnion([service.key, service.category])
        }
        strings.formUnion(known.compactMap(\.destination.string))
        for item in classes {
            if case let .name(name, _) = item.pattern {
                strings.insert(TableString(name: name))
            }
        }
        return strings
    }

    /// Every actor a record names.
    private func collectActors() -> Set<ActorName> {
        var actors: Set<ActorName> = paused
        actors.formUnion(usualUpload.keys)
        actors.formUnion(known.compactMap(\.actor))
        actors.formUnion(scopes.map(\.owner))
        actors.formUnion(rules.compactMap(\.subject.actor))
        actors.formUnion(grants.map(\.subject.actor))
        for session in sessions {
            actors.insert(.agent(session.root.agent))
            actors.formUnion(session.outer.map { .agent($0.agent) })
        }
        return actors
    }
}

/// The places of the strings and actors, once sorted, and the records made with them. Every string and actor a record
/// names was collected first, so every lookup finds its place.
private struct TableNumbering {
    let strings: [TableString]
    let actors: [TableActor]
    private let stringPlace: [TableString: UInt32]
    private let actorPlace: [ActorName: UInt32]

    init(strings collected: Set<TableString>, actors collectedActors: Set<ActorName>) {
        strings = collected.sorted { $0.precedes($1) }
        var stringPlace: [TableString: UInt32] = [:]
        for (index, string) in strings.enumerated() {
            stringPlace[string] = UInt32(index)
        }
        let records = collectedActors.map { actor -> (ActorName, TableActor) in
            let places = actor.strings.map { stringPlace[$0] ?? 0 }
            return switch actor {
            case .agent: (actor, TableActor(kind: .agent, first: places[0], second: 0))
            case .app: (actor, TableActor(kind: .app, first: places[0], second: places[1]))
            case .system: (actor, TableActor(kind: .system, first: 0, second: 0))
            }
        }.sorted { $0.1.order < $1.1.order }
        var actorPlace: [ActorName: UInt32] = [:]
        for (index, pair) in records.enumerated() {
            actorPlace[pair.0] = UInt32(index)
        }
        actors = records.map(\.1)
        self.stringPlace = stringPlace
        self.actorPlace = actorPlace
    }

    func string(_ string: TableString) -> UInt32 {
        stringPlace[string] ?? 0
    }

    func name(_ name: HostName) -> UInt32 {
        string(TableString(name: name))
    }

    func actor(_ actor: ActorName) -> UInt32 {
        actorPlace[actor] ?? 0
    }

    func root(_ name: RootName) -> TableRoot {
        TableRoot(agent: actor(.agent(name.agent)), process: name.process, rule: name.rule)
    }

    func service(_ name: ServiceName) -> TableService {
        TableService(key: string(name.key), category: string(name.category), scoring: name.scoring, ports: name.ports)
    }

    func serviceClass(_ name: ClassName, servicePlace: [UInt32: UInt32]) -> TableClass {
        let service = servicePlace[string(name.service)] ?? 0
        return switch name.pattern {
        case let .name(host, shared): TableClass(pattern: .name(self.name(host), shared: shared), service: service)
        case let .block(block): TableClass(pattern: .block(block), service: service)
        }
    }

    func scope(_ name: ScopeName, lists: [TableCounts]) -> TableScope {
        TableScope(
            owner: actor(name.owner),
            project: name.project,
            fromRegistry: name.fromRegistry,
            onNew: name.onNew,
            preset: name.preset,
            id: name.id,
            lists: lists
        )
    }

    func rule(_ name: RuleName, counts: TableCounts) -> TableRule {
        let subject: TableSubject = switch name.subject {
        case let .session(root): .session(self.root(root))
        case let .agentInProject(agent, project): .agentInProject(agent: actor(.agent(agent)), project: project)
        case let .actor(actor): .actor(self.actor(actor))
        case .everyone: .everyone
        }
        return TableRule(id: name.id, subject: subject, verdict: name.verdict, target: name.target, counts: counts)
    }

    func grant(_ name: GrantName) -> TableGrant {
        let subject: TableGrant.Subject = switch name.subject {
        case let .session(root): .session(self.root(root))
        case let .actor(actor): .actor(self.actor(actor))
        }
        let destination: TableGrant.Destination = switch name.destination {
        case let .host(host): .host(self.name(host))
        case let .address(address): .address(address)
        }
        return TableGrant(
            id: name.id,
            subject: subject,
            kind: name.kind,
            destination: destination,
            issued: name.issued,
            expires: name.expires
        )
    }

    func session(_ name: SessionName) -> TableSession {
        TableSession(
            root: root(name.root),
            kind: name.kind,
            project: name.project,
            outer: name.outer.map(root),
            leftOut: name.leftOut,
            isComplete: name.isComplete
        )
    }

    func known(_ name: KnownName) -> TableKnown {
        let destination: TableKnown.Destination = switch name.destination {
        case let .service(key): .service(string(key))
        case let .name(host): .name(self.name(host))
        case let .address(address): .address(address)
        }
        return TableKnown(actor: name.actor.map(actor) ?? TableLimits.wholeMac, destination: destination)
    }
}

/// The three entry sections, filled list by list in the order of the scopes and then the rules.
private struct EntrySections {
    var names: [TableNameEntry] = []
    var addresses: [TableAddressEntry] = []
    var groups: [TableGroupEntry] = []

    /// Adds one list's entries, each once, in their order, and gives their counts.
    mutating func add(_ list: [EntryName], numbering: TableNumbering) -> TableCounts {
        var listNames: Set<TableNameEntry> = []
        var listAddresses: Set<TableAddressEntry> = []
        var listGroups: Set<TableGroupEntry> = []
        for entry in list {
            switch entry.target {
            case let .name(name, kind):
                listNames.insert(TableNameEntry(name: numbering.name(name), kind: kind, terms: entry.terms))
            case let .block(block):
                listAddresses.insert(TableAddressEntry(block: block, terms: entry.terms))
            case let .group(kind, key):
                listGroups.insert(TableGroupEntry(kind: kind, key: key.map(numbering.string) ?? 0, terms: entry.terms))
            }
        }
        names += listNames.sorted { $0.order < $1.order }
        addresses += listAddresses.sorted { $0.order < $1.order }
        groups += listGroups.sorted { $0.order < $1.order }
        return TableCounts(
            names: UInt32(listNames.count),
            addresses: UInt32(listAddresses.count),
            groups: UInt32(listGroups.count)
        )
    }
}
