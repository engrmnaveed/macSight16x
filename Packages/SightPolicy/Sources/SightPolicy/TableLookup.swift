// SPDX-License-Identifier: Apache-2.0

/// Lookups in a table's sections, each a binary search in the section's own order.
extension DecisionTable {
    // MARK: Actors

    /// An actor's place, or `nil` if no record of the table names it.
    func place(of actor: ActorRef) -> UInt32? {
        let record: TableActor
        switch actor.kind {
        case let .agent(key):
            guard let string = pool.place(of: .agentKey, key.rawValue) else { return nil }
            record = TableActor(kind: .agent, first: string, second: 0)
        case let .app(signature):
            guard let team = pool.place(of: .team, signature.team),
                  let identifier = pool.place(of: .signingIdentifier, signature.signingIdentifier)
            else { return nil }
            record = TableActor(kind: .app, first: team, second: identifier)
        case .system:
            record = TableActor(kind: .system, first: 0, second: 0)
        }
        return actors.place(of: record.order, by: \.order).map { UInt32($0) }
    }

    /// The scopes of an actor: its default first, if it has one, then those of its projects.
    func scopes(of actor: UInt32) -> Range<Int> {
        let first = TableSearch.first(in: 0 ..< scopes.count) { scopes[$0].owner < actor }
        let end = TableSearch.first(in: first ..< scopes.count) { scopes[$0].owner == actor }
        return first ..< end
    }

    /// Whether an actor has a scope of its own.
    func hasScope(_ actor: UInt32) -> Bool {
        !scopes(of: actor).isEmpty
    }

    /// Whether an actor is paused.
    func isPaused(_ actor: UInt32) -> Bool {
        let place = TableSearch.first(in: 0 ..< paused.count) { paused[$0] < actor }
        return place < paused.count && paused[place] == actor
    }

    /// What the app said of a session, or `nil` if the table does not hold it.
    func session(_ root: TableRoot) -> TableSession? {
        sessions.place(of: root.order(), by: \.order).map { sessions[$0] }
    }

    // MARK: Classes

    /// A class domain of the knowledge base that a name is, or is under.
    struct NameClass {
        /// Where the domain stands in the string pool.
        let domain: UInt32

        /// The service it belongs to, as a place among the services.
        let service: UInt32

        /// Whether many customers share the domain, so that a name under it says nothing of whose it is.
        let isShared: Bool
    }

    /// The class whose domain is the name at `place`, if there is one.
    func nameClass(_ place: UInt32) -> NameClass? {
        let key = TableClass(pattern: .name(place, shared: false), service: 0).order
        guard let found = classes.place(of: key, by: \.order),
              case let .name(domain, isShared) = classes[found].pattern
        else { return nil }
        return NameClass(domain: domain, service: classes[found].service, isShared: isShared)
    }

    /// The class of the longest domain that a name is, or is under.
    func longestClass(_ name: NamePlaces) -> NameClass? {
        for place in name.domains.reversed() {
            if let found = nameClass(place) {
                return found
            }
        }
        return nil
    }

    /// The service of the class block of `length` that holds an address, if there is one.
    func service(holding address: PolicyAddress, length: UInt8) -> UInt32? {
        let key = TableClass(pattern: .block(TableBlock(holding: address, length: length)), service: 0).order
        return classes.place(of: key, by: \.order).map { classes[$0].service }
    }

    /// The service of the longest class block that holds an address. `lengths` are the lengths there are, longest
    /// first.
    func blockService(_ address: PolicyAddress, lengths: [UInt8]) -> UInt32? {
        for length in lengths {
            if let found = service(holding: address, length: length) {
                return found
            }
        }
        return nil
    }

    // MARK: History

    /// Whether an actor, or this Mac for `TableLimits.wholeMac`, has reached a service or a name.
    func holds(_ kind: TableKnownName.Kind, _ string: UInt32, for owner: UInt32) -> Bool {
        knownNames.place(of: TableKnownName(actor: owner, kind: kind, string: string).order, by: \.order) != nil
    }

    /// Whether an actor, or this Mac for `TableLimits.wholeMac`, has reached an address.
    func holds(_ address: PolicyAddress, for owner: UInt32) -> Bool {
        knownAddresses.place(of: TableKnownAddress(actor: owner, address: address).order, by: \.order) != nil
    }

    /// How many bytes an actor usually uploads to a new destination, or `nil` if the table does not say.
    func usualUpload(of actor: UInt32) -> UInt64? {
        usualUpload.place(of: TableUsualUpload(actor: actor, bytes: 0).order, by: \.order).map { usualUpload[$0].bytes }
    }
}

extension TableBlock {
    /// The block of `length` leading bits that holds an address in its one form.
    init(holding address: PolicyAddress, length: UInt8) {
        family = address.family
        self.length = length
        prefix = PolicyAddress(
            family: address.family,
            high: address.high & AddressRange.highMask(address.family, length),
            low: address.low & AddressRange.lowMask(address.family, length)
        )
    }
}
