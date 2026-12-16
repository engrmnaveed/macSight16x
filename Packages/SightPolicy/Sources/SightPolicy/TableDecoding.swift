// SPDX-License-Identifier: Apache-2.0

import Foundation

/// One pass over the sections, so that a reference always points at a section already read. The checks that need
/// only the directory's counts come before anything is allocated for a record, and the scopes and rules, which are
/// small, are read before the entry sections, so that the entry counts are checked before the entries are read.
struct TableDecoding {
    struct Place {
        let offset: Int
        let count: Int
    }

    let reader: ByteReader
    let places: [Place]
    let header: TableHeader

    private(set) var pool = TablePool()
    private var uses: [TableString.Use] = []
    private var stringUsed: [Bool] = []
    private(set) var actors: [TableActor] = []
    private var actorUsed: [Bool] = []

    init(reader: ByteReader, places: [Place], header: TableHeader) {
        self.reader = reader
        self.places = places
        self.header = header
    }

    func place(_ section: TableSection) -> Place {
        places[Int(section.rawValue) - 1]
    }

    func count(_ section: TableSection) -> Int {
        place(section).count
    }

    /// Reads every record of a section, each at its place, after reserving room for exactly its count.
    func records<Record>(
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
    static func ascending(_ section: TableSection, _ keys: some Sequence<TableOrder>) throws(TableRefusal) {
        guard TableOrder.isStrictlyAscending(keys) else { throw .recordsOutOfOrder(section) }
    }

    /// Checks a reference to a string of `kind` that may be used as `use`, and marks the string used.
    mutating func string(
        _ place: UInt32,
        _ kind: TableString.Kind,
        _ use: TableString.Use = .key,
        from section: TableSection
    ) throws(TableRefusal) {
        let index = Int(place)
        guard index < pool.count, pool.kind(index) == kind, uses[index].contains(use) else {
            throw .referenceNotValid(section)
        }
        stringUsed[index] = true
    }

    /// Checks a reference to an actor, of `kind` if one is named, and marks the actor used.
    mutating func actor(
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

    mutating func root(_ root: TableRoot, from section: TableSection) throws(TableRefusal) {
        try actor(root.agent, .agent, from: section)
    }

    mutating func table() throws(TableRefusal) -> DecisionTable {
        let stringCount = try checkCounts()
        try readStrings(count: stringCount)
        try readActors()
        let (services, classes) = try readServicesAndClasses()
        let scopes = try readScopes()
        let rules = try readRules()
        try Self.checkEntryTotals(
            scopes: scopes,
            rules: rules,
            names: count(.nameEntries),
            addresses: count(.addressEntries),
            groups: count(.groupEntries)
        )
        let entries = try readEntries()
        try Self.checkLists(
            scopes: scopes,
            rules: rules,
            entries: entries,
            suffixListNotKnown: header.suffixListNotKnown
        )
        let grants = try readGrants()
        let sessions = try readSessions()
        let knownNames = try readKnownNames()
        let knownAddresses = try readKnownAddresses()
        let usualUpload = try readUsualUpload()
        let paused = try readPaused()
        guard stringUsed.allSatisfy(\.self) else { throw .notReferenced(.strings) }
        guard actorUsed.allSatisfy(\.self) else { throw .notReferenced(.actors) }
        return DecisionTable(
            header: header,
            pool: pool,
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
            knownNames: knownNames,
            knownAddresses: knownAddresses,
            usualUpload: usualUpload,
            paused: paused
        )
    }

    /// What the directory's counts alone show, before anything is allocated: every service needs a class that names
    /// it, and there cannot be more actors or strings than records that may refer to one. The string pool is walked
    /// once without allocating to count its strings, and the count is given back to size the pool.
    private func checkCounts() throws(TableRefusal) -> Int {
        guard count(.services) <= count(.classes) else { throw .notReferenced(.services) }
        let actorReferences = count(.scopes) + count(.rules) + count(.grants)
            + count(.sessions) * (1 + TableLimits.sessionsInChain) + count(.knownNames) + count(.knownAddresses)
            + count(.usualUpload) + count(.paused)
        guard count(.actors) <= actorReferences else { throw .notReferenced(.actors) }
        let stringReferences = 2 * count(.actors) + 2 * count(.services) + count(.classes) + count(.nameEntries)
            + count(.groupEntries) + count(.grants) + count(.knownNames)
        let strings = try countStrings()
        guard strings <= stringReferences else { throw .notReferenced(.strings) }
        return strings
    }

    /// The number of strings in the pool, from each one's length, with the same checks on lengths as reading it.
    private func countStrings() throws(TableRefusal) -> Int {
        let place = place(.strings)
        let end = place.offset + place.count
        var offset = place.offset
        var count = 0
        while offset < end {
            guard end - offset >= 3 else { throw .stringNotValid }
            let length = try Int(reader.u8(offset + 1))
            guard length >= 1, length <= end - offset - 2 else { throw .stringNotValid }
            offset += 2 + length
            count += 1
        }
        return count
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
        let listNotKnown = header.suffixListNotKnown
        let names = try records(.nameEntries) { reader, offset throws(TableRefusal) in
            try TableNameEntry.read(reader, at: offset, suffixListNotKnown: listNotKnown)
        }
        for entry in names {
            try string(entry.name, .name, .writtenName, from: .nameEntries)
        }
        let addresses = try records(.addressEntries, TableAddressEntry.read)
        let groups = try records(.groupEntries) { reader, offset throws(TableRefusal) in
            try TableGroupEntry.read(reader, at: offset, suffixListNotKnown: listNotKnown)
        }
        for entry in groups {
            switch entry.kind {
            case .anywhere: break
            case .category: try string(entry.key, .categoryKey, from: .groupEntries)
            case .service: try string(entry.key, .serviceKey, from: .groupEntries)
            }
        }
        return Entries(names: names, addresses: addresses, groups: groups)
    }

    /// Walks the pool: each string's kind, length and bytes, checked by its kind's rule and against the one before it,
    /// then added to one run of bytes with a word for it. `count` is the number of strings the walk before it found,
    /// so the run and the words are each allocated once, at their size.
    private mutating func readStrings(count: Int) throws(TableRefusal) {
        let place = place(.strings)
        let end = place.offset + place.count
        // Each string's kind and length take two bytes of the section that the run does not hold.
        pool = TablePool(reservingStrings: count, bytes: place.count - 2 * count)
        uses.reserveCapacity(count)
        var offset = place.offset
        while offset < end {
            guard end - offset >= 3 else { throw .stringNotValid }
            let length = try Int(reader.u8(offset + 1))
            guard let kind = try TableString.Kind(rawValue: reader.u8(offset)), length >= 1, length <= end - offset - 2
            else { throw .stringNotValid }
            let bytes = try reader.slice(offset + 2, length)
            guard let use = TableString.use(of: kind, bytes) else { throw .stringNotValid }
            let last = pool.count - 1
            if last >= 0, !TableString.precedes(pool.kind(last), pool.bytes(last), kind, bytes) {
                throw .recordsOutOfOrder(.strings)
            }
            pool.append(kind, bytes)
            uses.append(use)
            offset += 2 + length
        }
        stringUsed = [Bool](repeating: false, count: pool.count)
    }
}
