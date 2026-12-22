// SPDX-License-Identifier: Apache-2.0

extension TableBuilder {
    /// The records of a table that was made, by name again: building them gives the same table. So a table can be
    /// changed and made again without the policy or the data files it was compiled from
    /// (`DecisionTable.replacingPauses(with:generation:)`).
    init(_ table: DecisionTable) {
        let names = TableNaming(table)
        let lists = TableDecoding.lists(
            scopes: table.scopes,
            rules: table.rules,
            entries: TableDecoding.Entries(
                names: table.nameEntries,
                addresses: table.addressEntries,
                groups: table.groupEntries
            )
        ).map(names.entries)
        // Every scope's lists come first, scope by scope, then one list for each rule.
        let perScope = ScopeList.allCases.count
        let ruleLists = lists.dropFirst(table.scopes.count * perScope)
        scopes = table.scopes.enumerated().map { place, scope in
            names.scope(scope, lists: Array(lists[place * perScope ..< (place + 1) * perScope]))
        }
        rules = zip(table.rules, ruleLists).map(names.rule)
        grants = table.grants.map(names.grant)
        services = table.services.map(names.service)
        classes = table.classes.map { names.serviceClass($0, of: table.services) }
        sessions = table.sessions.map(names.session)
        known = Set(table.knownNames.map(names.known) + table.knownAddresses.map(names.known))
        usualUpload = Dictionary(table.usualUpload.map { (names.actor($0.actor), $0.bytes) }) { first, _ in first }
        paused = Set(table.paused.map(names.actor))
    }
}

/// Turns the places a table's records hold back into what they name. A table is made only by the compiler or by the
/// decoder, which checks every place, so each one read here is in its section.
private struct TableNaming {
    private let strings: [TableString]
    private let actors: [ActorName]

    init(_ table: DecisionTable) {
        let pool = table.pool
        let strings = (0 ..< pool.count).map { TableString(kind: pool.kind($0), bytes: Array(pool.bytes($0))) }
        self.strings = strings
        actors = table.actors.map { actor in
            switch actor.kind {
            case .agent: .agent(strings[Int(actor.first)].bytes)
            case .app: .app(team: strings[Int(actor.first)].bytes, identifier: strings[Int(actor.second)].bytes)
            case .system: .system
            }
        }
    }

    func string(_ place: UInt32) -> TableString {
        strings[Int(place)]
    }

    func actor(_ place: UInt32) -> ActorName {
        actors[Int(place)]
    }

    /// The key of the agent at a place, the bytes of its one string.
    private func agent(_ place: UInt32) -> [UInt8] {
        actor(place).strings.first?.bytes ?? []
    }

    private func root(_ root: TableRoot) -> RootName {
        RootName(agent: agent(root.agent), process: root.process, rule: root.rule)
    }

    func entries(_ list: TableDecoding.ListEntries) -> [EntryName] {
        list.names.map { EntryName(target: .name(string($0.name), $0.kind), terms: $0.terms) }
            + list.addresses.map { EntryName(target: .block($0.block), terms: $0.terms) }
            + list.groups.map { entry in
                let key = entry.kind == .anywhere ? nil : string(entry.key)
                return EntryName(target: .group(entry.kind, key), terms: entry.terms)
            }
    }

    func scope(_ scope: TableScope, lists: [[EntryName]]) -> ScopeName {
        ScopeName(
            id: scope.id,
            owner: actor(scope.owner),
            project: scope.project,
            fromRegistry: scope.fromRegistry,
            onNew: scope.onNew,
            preset: scope.preset,
            lists: lists
        )
    }

    func rule(_ rule: TableRule, entries: [EntryName]) -> RuleName {
        let subject: SubjectName = switch rule.subject {
        case let .session(root): .session(self.root(root))
        case let .agentInProject(agent, project): .agentInProject(self.agent(agent), project)
        case let .actor(actor): .actor(self.actor(actor))
        case .everyone: .everyone
        }
        return RuleName(id: rule.id, subject: subject, verdict: rule.verdict, target: rule.target, entries: entries)
    }

    func grant(_ grant: TableGrant) -> GrantName {
        let subject: GrantName.Subject = switch grant.subject {
        case let .session(root): .session(self.root(root))
        case let .actor(actor): .actor(self.actor(actor))
        }
        let destination: GrantName.Destination = switch grant.destination {
        case let .host(name): .host(string(name))
        case let .address(address): .address(address)
        }
        return GrantName(
            id: grant.id,
            subject: subject,
            kind: grant.kind,
            destination: destination,
            issued: grant.issued,
            expires: grant.expires
        )
    }

    func service(_ service: TableService) -> ServiceName {
        ServiceName(
            key: string(service.key),
            category: string(service.category),
            scoring: service.scoring,
            ports: service.ports
        )
    }

    func serviceClass(_ item: TableClass, of services: [TableService]) -> ClassName {
        let pattern: ClassName.Pattern = switch item.pattern {
        case let .name(name, shared): .name(string(name), shared: shared)
        case let .block(block): .block(block)
        }
        return ClassName(pattern: pattern, service: string(services[Int(item.service)].key))
    }

    func session(_ session: TableSession) -> SessionName {
        SessionName(
            root: root(session.root),
            kind: session.kind,
            project: session.project,
            outer: session.outer.map(root),
            leftOut: session.leftOut,
            isComplete: session.isComplete
        )
    }

    func known(_ record: TableKnownName) -> KnownName {
        let name = string(record.string)
        let destination: KnownName.Destination = switch record.kind {
        case .service: .service(name)
        case .registrableDomain: .registrableDomain(name)
        case .host: .host(name)
        }
        return KnownName(actor: owner(record.actor), destination: destination)
    }

    func known(_ record: TableKnownAddress) -> KnownName {
        KnownName(actor: owner(record.actor), destination: .address(record.address))
    }

    /// Whose history a record is: an actor's, or `nil` for this Mac's.
    private func owner(_ place: UInt32) -> ActorName? {
        place == TableLimits.wholeMac ? nil : actor(place)
    }
}
