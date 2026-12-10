// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One pass over the sections, in the order the table holds them, so that a reference always points at a section
/// already read.
struct TableDecoding {
    struct Place {
        let offset: Int
        let count: Int
    }

    let reader: ByteReader
    let places: [Place]

    private var strings: [TableString] = []
    private var uses: [TableString.Use] = []
    private var stringUsed: [Bool] = []
    private var actors: [TableActor] = []
    private var actorUsed: [Bool] = []

    init(reader: ByteReader, places: [Place]) {
        self.reader = reader
        self.places = places
    }

    private func place(_ section: TableSection) -> Place {
        places[Int(section.rawValue) - 1]
    }

    /// Reads every record of a section, each at its place, after reserving room for exactly its count.
    private func records<Record>(
        _ section: TableSection,
        _ read: (ByteReader, Int) throws(TableRefusal) -> Record
    ) throws(TableRefusal) -> [Record] {
        let place = place(section)
        var records: [Record] = []
        records.reserveCapacity(place.count)
        for index in 0 ..< place.count {
            try records.append(read(reader, place.offset + index * section.recordBytes))
        }
        return records
    }

    /// Refuses a section whose records are not in strictly ascending order.
    private static func ascending(_ section: TableSection, _ keys: some Sequence<TableOrder>) throws(TableRefusal) {
        guard TableOrder.isStrictlyAscending(keys) else { throw .recordsOutOfOrder(section) }
    }

    /// Checks a reference to a string of `kind` that may be used as `use`, and marks the string used.
    private mutating func string(
        _ place: UInt32,
        _ kind: TableString.Kind,
        _ use: TableString.Use = .key,
        from section: TableSection
    ) throws(TableRefusal) {
        let index = Int(place)
        guard index < strings.count, strings[index].kind == kind, uses[index].contains(use) else {
            throw .referenceNotValid(section)
        }
        stringUsed[index] = true
    }

    /// Checks a reference to an actor, of `kind` if one is named, and marks the actor used.
    private mutating func actor(
        _ place: UInt32,
        _ kind: TableActor.Kind? = nil,
        from section: TableSection
    ) throws(TableRefusal) {
        let index = Int(place)
        guard index < actors.count, kind.map({ $0 == actors[index].kind }) ?? true else {
            throw .referenceNotValid(section)
        }
        actorUsed[index] = true
    }

    private mutating func root(_ root: TableRoot, from section: TableSection) throws(TableRefusal) {
        try actor(root.agent, .agent, from: section)
    }

    mutating func table(header: TableHeader) throws(TableRefusal) -> DecisionTable {
        try readStrings()
        try readActors()
        let (services, classes) = try readServicesAndClasses()
        let scopes = try readScopes()
        let entries = try readEntries()
        let rules = try readRules()
        try Self.checkLists(scopes: scopes, rules: rules, entries: entries)
        let grants = try readGrants()
        let sessions = try readSessions()
        let known = try readKnown()
        let usualUpload = try records(.usualUpload, TableUsualUpload.read)
        for item in usualUpload {
            try actor(item.actor, from: .usualUpload)
        }
        try Self.ascending(.usualUpload, usualUpload.map(\.order))
        let paused = try records(.paused) { reader, offset throws(TableRefusal) in try reader.u32(offset) }
        for item in paused {
            try actor(item, from: .paused)
        }
        try Self.ascending(.paused, paused.map { TableOrder(first: UInt64($0)) })
        guard stringUsed.allSatisfy(\.self) else { throw .notReferenced(.strings) }
        guard actorUsed.allSatisfy(\.self) else { throw .notReferenced(.actors) }
        return DecisionTable(
            header: header,
            strings: strings,
            actors: actors,
            services: services,
            classes: classes,
            scopes: scopes,
            nameEntries: entries.names,
            addressEntries: entries.addresses,
            groupEntries: entries.groups,
            rules: rules,
            grants: grants,
            sessions: sessions,
            known: known,
            usualUpload: usualUpload,
            paused: paused
        )
    }

    private mutating func readActors() throws(TableRefusal) {
        actors = try records(.actors, TableActor.read)
        actorUsed = [Bool](repeating: false, count: actors.count)
        for actor in actors {
            switch actor.kind {
            case .agent: try string(actor.first, .agentKey, from: .actors)
            case .app:
                try string(actor.first, .team, from: .actors)
                try string(actor.second, .signingIdentifier, from: .actors)
            case .system: break
            }
        }
        try Self.ascending(.actors, actors.map(\.order))
    }

    /// The services and their classes; every service must have a class.
    private mutating func readServicesAndClasses() throws(TableRefusal) -> ([TableService], [TableClass]) {
        let services = try records(.services, TableService.read)
        for service in services {
            try string(service.key, .serviceKey, from: .services)
            try string(service.category, .categoryKey, from: .services)
        }
        try Self.ascending(.services, services.map(\.order))
        let classes = try records(.classes, TableClass.read)
        var serviceUsed = [Bool](repeating: false, count: services.count)
        for item in classes {
            guard Int(item.service) < services.count else { throw .referenceNotValid(.classes) }
            serviceUsed[Int(item.service)] = true
            if case let .name(name, _) = item.pattern {
                try string(name, .name, .writtenName, from: .classes)
            }
        }
        try Self.ascending(.classes, classes.map(\.order))
        guard serviceUsed.allSatisfy(\.self) else { throw .notReferenced(.services) }
        return (services, classes)
    }

    /// The three entry sections, as read.
    struct Entries {
        let names: [TableNameEntry]
        let addresses: [TableAddressEntry]
        let groups: [TableGroupEntry]
    }

    private mutating func readEntries() throws(TableRefusal) -> Entries {
        let names = try records(.nameEntries, TableNameEntry.read)
        for entry in names {
            try string(entry.name, .name, .writtenName, from: .nameEntries)
        }
        let addresses = try records(.addressEntries, TableAddressEntry.read)
        let groups = try records(.groupEntries, TableGroupEntry.read)
        for entry in groups {
            switch entry.kind {
            case .anywhere: break
            case .category: try string(entry.key, .categoryKey, from: .groupEntries)
            case .service: try string(entry.key, .serviceKey, from: .groupEntries)
            }
        }
        return Entries(names: names, addresses: addresses, groups: groups)
    }

    private mutating func readSessions() throws(TableRefusal) -> [TableSession] {
        let sessions = try records(.sessions, TableSession.read)
        for session in sessions {
            try root(session.root, from: .sessions)
            for outer in session.outer {
                try root(outer, from: .sessions)
            }
        }
        try Self.ascending(.sessions, sessions.map(\.order))
        return sessions
    }

    private mutating func readKnown() throws(TableRefusal) -> [TableKnown] {
        let known = try records(.known, TableKnown.read)
        for item in known {
            if item.actor != TableLimits.wholeMac {
                try actor(item.actor, from: .known)
            }
            switch item.destination {
            case let .service(key): try string(key, .serviceKey, from: .known)
            case let .name(name): try string(name, .name, .observedName, from: .known)
            case .address: break
            }
        }
        try Self.ascending(.known, known.map(\.order))
        return known
    }

    /// Walks the pool: each string's kind, length and bytes, checked by its kind's rule and against the one before it.
    private mutating func readStrings() throws(TableRefusal) {
        let place = place(.strings)
        let end = place.offset + place.count
        // Every string takes at least three bytes.
        strings.reserveCapacity(place.count / 3)
        uses.reserveCapacity(place.count / 3)
        var offset = place.offset
        while offset < end {
            guard end - offset >= 3 else { throw .stringNotValid }
            let length = try Int(reader.u8(offset + 1))
            guard let kind = try TableString.Kind(rawValue: reader.u8(offset)), length >= 1, length <= end - offset - 2
            else { throw .stringNotValid }
            let string = try TableString(kind: kind, bytes: reader.array(offset + 2, length))
            guard let use = string.use else { throw .stringNotValid }
            if let last = strings.last, !last.precedes(string) {
                throw .recordsOutOfOrder(.strings)
            }
            strings.append(string)
            uses.append(use)
            offset += 2 + length
        }
        stringUsed = [Bool](repeating: false, count: strings.count)
    }

    private mutating func readScopes() throws(TableRefusal) -> [TableScope] {
        let scopes = try records(.scopes, TableScope.read)
        for scope in scopes {
            try actor(scope.owner, from: .scopes)
            let ownerKind = actors[Int(scope.owner)].kind
            guard scope.project == nil || ownerKind == .agent else { throw .scopeNotValid }
            if scope.fromRegistry {
                // A registry default: an agent's or bot's, for no project, with no identifier of its own, from a
                // preset a registry may name.
                let fromFile = [PresetKey.codingAgent, .modelOnly, .assistantBot].contains(scope.preset)
                guard ownerKind == .agent, scope.project == nil, scope.id == UUIDWords.zero, fromFile else {
                    throw .scopeNotValid
                }
            }
        }
        try Self.ascending(.scopes, scopes.map(\.order))
        let ids = scopes.filter { !$0.fromRegistry }.map(\.id)
        guard Set(ids).count == ids.count else { throw .repeatedIdentifier(.scopes) }
        return scopes
    }

    private mutating func readRules() throws(TableRefusal) -> [TableRule] {
        let rules = try records(.rules, TableRule.read)
        for rule in rules {
            switch rule.subject {
            case let .session(root): try self.root(root, from: .rules)
            case let .agentInProject(agent, _): try actor(agent, .agent, from: .rules)
            case let .actor(index): try actor(index, from: .rules)
            case .everyone: break
            }
        }
        try Self.ascending(.rules, rules.map(\.order))
        guard Set(rules.map(\.id)).count == rules.count else { throw .repeatedIdentifier(.rules) }
        return rules
    }

    private mutating func readGrants() throws(TableRefusal) -> [TableGrant] {
        let grants = try records(.grants, TableGrant.read)
        for grant in grants {
            switch grant.subject {
            case let .session(root): try self.root(root, from: .grants)
            case let .actor(index): try actor(index, from: .grants)
            }
            if case let .host(name) = grant.destination {
                try string(name, .name, .writtenName, from: .grants)
            }
        }
        try Self.ascending(.grants, grants.map(\.order))
        guard Set(grants.map(\.id)).count == grants.count else { throw .repeatedIdentifier(.grants) }
        return grants
    }
}

extension TableDecoding {
    /// The entries of every list of every scope, then of every rule, follow one another; the counts must add up to
    /// each entry section exactly, each entry must carry its list's or rule's verdict, and each list's entries must
    /// be in strictly ascending order.
    static func checkLists(
        scopes: [TableScope],
        rules: [TableRule],
        entries: Entries
    ) throws(TableRefusal) {
        let names = entries.names
        let addresses = entries.addresses
        let groups = entries.groups
        var lists: [(TableCounts, Verdict)] = []
        for scope in scopes {
            for (list, counts) in zip(ScopeList.allCases, scope.lists) {
                lists.append((counts, list.verdict))
            }
        }
        for rule in rules {
            lists.append((rule.counts, rule.verdict))
        }
        // Totals in 64 bits: at most 16,384 lists of at most 2^32 - 1 each, so no sum can overflow.
        let totals = lists.reduce((0, 0, 0)) { sum, list in
            (sum.0 + Int(list.0.names), sum.1 + Int(list.0.addresses), sum.2 + Int(list.0.groups))
        }
        guard totals == (names.count, addresses.count, groups.count) else { throw .entryCountsWrong }
        var start = (0, 0, 0)
        for (counts, verdict) in lists {
            let end = (start.0 + Int(counts.names), start.1 + Int(counts.addresses), start.2 + Int(counts.groups))
            try check(names[start.0 ..< end.0], verdict, .nameEntries, \.terms, \.order)
            try check(addresses[start.1 ..< end.1], verdict, .addressEntries, \.terms, \.order)
            try check(groups[start.2 ..< end.2], verdict, .groupEntries, \.terms, \.order)
            start = end
        }
    }

    static func check<Entry>(
        _ entries: ArraySlice<Entry>,
        _ verdict: Verdict,
        _ section: TableSection,
        _ terms: KeyPath<Entry, TableEntryTerms>,
        _ order: KeyPath<Entry, TableOrder>
    ) throws(TableRefusal) {
        for entry in entries where entry[keyPath: terms].verdict != verdict {
            throw .entryNotOfItsList(section)
        }
        try ascending(section, entries.map { $0[keyPath: order] })
    }
}
