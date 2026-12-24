// SPDX-License-Identifier: Apache-2.0

import GRDB

/// What is made again of an actor that keeps what its other connections show, once some of its connections were
/// cleared: its contacts, and which connection was the first at a place (store.md §15.8).
extension FlowScrub {
    /// An actor at a place.
    struct Pair: Hashable {
        let actor: Int64
        let destination: Int64
    }

    /// The first connection made at a place, of those about to be cleared.
    struct Earliest {
        let flow: Int64
        let firstSeen: Double

        /// Whether it says that something had been there before it.
        let wasNotNew: Bool
    }

    /// When an actor was at a place first, and when last.
    fileprivate struct Seen: Equatable {
        let first: Double
        let last: Double

        init(first: Double, last: Double) {
            (self.first, self.last) = (first, last)
        }

        init(_ row: FlowRow) throws {
            try self.init(first: row.value("first_seen"), last: row.value("last_seen"))
        }

        func with(_ other: Seen) -> Seen {
            Seen(first: min(first, other.first), last: max(last, other.last))
        }

        /// What is left of this contact once connections were cleared that began within some spans, where the
        /// connections still stored say `stored`. With none of those, the first sighting is the last thing known of
        /// one that began before them (`FlowPlace.lost(by:firstSeen:lastSeen:)`).
        func left(by stored: Seen?, clearedIn spans: [ClosedRange<Double>]) -> Seen? {
            guard spans.contains(where: { $0.overlaps(first ... max(first, last)) }) else { return self }
            guard !spans.contains(where: { $0.contains(first) }) else { return stored }
            return Seen(first: first, last: max(first, stored?.last ?? first))
        }
    }

    /// A contact as an actor's stored connections have it: not at all where none is left.
    struct Contact {
        let destination: Int64
        fileprivate let seen: Seen?
    }

    // MARK: - Before anything is cleared

    /// Whether something else reached each place before these actors did: the first connection made there is still
    /// stored and says that it was not new for this Mac, and no contact of the actors is older than what is stored. An
    /// older one may be the browser's own.
    func othersBefore(at places: [Int64: Earliest], reachedBy actors: Set<Int64>) throws -> [Int64: Bool] {
        let older = try connection.cachedStatement(sql: StoreSQL.programContactOlder)
        let actors = try FlowColumns.list(actors.sorted())
        return try Dictionary(uniqueKeysWithValues: places.map { destination, first in
            guard first.wasNotNew else { return (destination, false) }
            let hasOlder = try Bool.fetchOne(older, arguments: [
                "destination": destination, "first_seen": first.firstSeen, "actors": actors,
            ])
            return (destination, hasOlder == false)
        })
    }

    // MARK: - After it

    /// Makes an actor's contacts again from the connections it still has, and returns the places where that changed
    /// one. A contact that none of them backs goes: the browser may have been the one that made it.
    ///
    /// Where it is known when the cleared connections can have begun, only what they can have made of a contact is
    /// (`contactsAstray(of:clearedIn:)`).
    func renewContacts(of actor: Int64, clearedIn spans: [ClosedRange<Double>]? = nil) throws -> [Int64] {
        let contacts = try contactsAstray(of: actor, clearedIn: spans)
        let set = try connection.cachedStatement(sql: StoreSQL.contactSet)
        let delete = try connection.cachedStatement(sql: StoreSQL.contactDelete)
        for contact in contacts {
            let whose: FlowColumns = ["actor": actor, "destination": contact.destination]
            if let seen = contact.seen {
                try set.execute(arguments: (whose + ["first_seen": seen.first, "last_seen": seen.last]).arguments)
            } else {
                try delete.execute(arguments: whose.arguments)
            }
        }
        return contacts.map(\.destination)
    }

    /// An actor's contacts that say something else than its stored connections, with what those say. Only one entry for
    /// each place is held for it.
    ///
    /// A contact goes on for as long as the actor comes back, so it can be far older than any connection still stored.
    /// Given the spans in which every cleared connection began, one that was over before them or began after them is
    /// not theirs and stands. One that began outside them began without them, and keeps its first sighting.
    func contactsAstray(of actor: Int64, clearedIn spans: [ClosedRange<Double>]? = nil) throws -> [Contact] {
        var stored: [Int64: Seen] = [:]
        let flows = try connection.cachedStatement(sql: StoreSQL.actorPlaces)
        try FlowRow.forEach(flows, ["actor": actor]) { row in
            let (destination, seen): (Int64, Seen) = try (row.value("destination"), Seen(row))
            stored[destination] = stored[destination]?.with(seen) ?? seen
        }
        let contacts = try connection.cachedStatement(sql: StoreSQL.actorContacts)
        return try FlowRow.read(contacts, ["actor": actor]) { row in
            let (destination, own): (Int64, Seen) = try (row.value("destination"), Seen(row))
            var seen = stored[destination]
            if let spans {
                seen = own.left(by: seen, clearedIn: spans)
            }
            return seen == own ? nil : Contact(destination: destination, seen: seen)
        }
    }

    /// Works out again which connection is an actor's first at a place, and which is this Mac's. Of each place it is
    /// told whether something else was there before the browser.
    mutating func renewFirsts(_ pairs: Set<Pair>, at places: [Int64: Bool]) throws {
        for pair in pairs.sorted(by: { ($0.destination, $0.actor) < ($1.destination, $1.actor) }) {
            let place = FlowPlace(id: pair.destination, connection: connection)
            next += try place.renewFirst(of: pair.actor, revision: next) ? 1 : 0
        }
        // Where something else was there before the browser, others' answers never rested on it.
        for (destination, othersBefore) in places.sorted(by: { $0.key < $1.key }) where !othersBefore {
            let place = FlowPlace(id: destination, connection: connection)
            next += try place.renewFirstOfMac(revision: next) ? 1 : 0
            next += try place.endOtherFirst(revision: next) ? 1 : 0
        }
    }
}
