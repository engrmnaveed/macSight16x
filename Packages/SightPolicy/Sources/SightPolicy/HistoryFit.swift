// SPDX-License-Identifier: Apache-2.0

/// Chooses how much of what actors have already reached a table holds, so that history never stops a policy from
/// compiling (policy-engine §8.2). The policy without history must fit on its own; history is then left out, record
/// by record in a fixed order, until the whole table fits every cap and 4 MiB.
///
/// Leaving out a known destination only makes it look new, which is the stricter side. A usual upload is left out
/// only if the table cannot fit with no known destination at all, and the header then says so, so that a missing one
/// is read strictly.
///
/// The order, so the same inputs always keep the same records:
/// 1. Actors that only history names take the places the policy leaves among the actors: those with a usual upload
///    first, then the others, each in the table's actor order. The history of an actor with no place is left out.
/// 2. Known records are kept by kind (services, registrable domains, exact hosts, addresses), then by actor in the
///    table's order with this Mac last, then by value; they are left out from the end of that order, so addresses go
///    first, and within a kind this Mac's records go before any actor's.
/// 3. Usual uploads, last of all, from the end of the table's actor order.
struct HistoryFit {
    /// What the table keeps, and whether anything was left out.
    struct Kept {
        var known: Set<KnownName>
        var usualUpload: [ActorName: UInt64]
        var knownShed: Bool
        var usualUploadsShed: Bool
    }

    /// The history kept for a table whose records apart from history are measured by `base`, which fits.
    static func fit(
        base: TableBuilder.Measure,
        known: Set<KnownName>,
        usualUpload: [ActorName: UInt64]
    ) -> Kept {
        var fit = HistoryFit(base: base)
        let admitted = fit.admit(known: known, usualUpload: usualUpload)
        let uploads = usualUpload.filter { admitted.contains($0.key) }
        let records = known.filter { $0.actor.map(admitted.contains) ?? true }
        var kept = Kept(
            known: records,
            usualUpload: uploads,
            knownShed: records.count < known.count,
            usualUploadsShed: uploads.count < usualUpload.count
        )
        for actor in uploads.keys {
            fit.add(actor: actor, string: nil, section: .usualUpload)
        }
        for record in records {
            fit.add(record)
        }
        guard !fit.fits else { return kept }

        // Left out from the end of the order they are kept in, known destinations first.
        var inOrder = records.map { (key: $0.keepKey, record: $0) }.sorted { $0.key < $1.key }.map(\.record)
        var uploadOrder = Self.inOrder(uploads.keys)
        while !fit.fits {
            if let last = inOrder.popLast() {
                fit.remove(last)
                kept.known.remove(last)
                kept.knownShed = true
            } else if let last = uploadOrder.popLast() {
                fit.remove(actor: last, string: nil, section: .usualUpload)
                kept.usualUpload[last] = nil
                kept.usualUploadsShed = true
            } else {
                // The table without history fits, so this is never reached.
                break
            }
        }
        return kept
    }

    private let baseStrings: Set<TableString>
    private let baseActors: Set<ActorName>
    private let baseBytes: Int
    private let baseStringBytes: Int

    private var stringUses: [TableString: Int] = [:]
    private var actorUses: [ActorName: Int] = [:]
    private var extraStringBytes = 0
    private var counts: [TableSection: Int] = [:]

    private init(base: TableBuilder.Measure) {
        baseStrings = base.strings
        baseActors = base.actors
        baseBytes = base.encodedByteCount
        baseStringBytes = base.count(.strings)
    }

    /// The actors only history names that get a place among the actors, with every actor the policy names.
    private func admit(known: Set<KnownName>, usualUpload: [ActorName: UInt64]) -> Set<ActorName> {
        let room = max(0, TableSection.actors.maximumCount - baseActors.count)
        let uploading = Self.inOrder(usualUpload.keys.filter { !baseActors.contains($0) })
        let others = Self.inOrder(Set(known.compactMap(\.actor)).subtracting(baseActors).subtracting(uploading))
        return baseActors.union((uploading + others).prefix(room))
    }

    /// Actors in the table's order.
    private static func inOrder(_ actors: some Sequence<ActorName>) -> [ActorName] {
        actors.map { (key: $0.orderBytes, actor: $0) }.sorted { $0.key.lexicographicallyPrecedes($1.key) }.map(\.actor)
    }

    /// Whether the table fits every cap and the size limit with the history added so far.
    private var fits: Bool {
        let extraActors = actorUses.count
        let records = [TableSection.knownNames, .knownAddresses, .usualUpload]
        let recordBytes = records.reduce(0) { $0 + count($1) * $1.recordBytes }
        return baseStringBytes + extraStringBytes <= TableSection.strings.maximumCount
            && baseActors.count + extraActors <= TableSection.actors.maximumCount
            && records.allSatisfy { count($0) <= $0.maximumCount }
            && baseBytes + extraStringBytes + extraActors * TableSection.actors.recordBytes + recordBytes
            <= TableLimits.totalBytes
    }

    private func count(_ section: TableSection) -> Int {
        counts[section, default: 0]
    }

    private mutating func add(_ record: KnownName) {
        add(actor: record.actor, string: record.destination.string, section: record.section)
    }

    private mutating func remove(_ record: KnownName) {
        remove(actor: record.actor, string: record.destination.string, section: record.section)
    }

    /// Counts one record of `section` that names `actor` (none for this Mac) and `string`.
    private mutating func add(actor: ActorName?, string: TableString?, section: TableSection) {
        counts[section, default: 0] += 1
        if let actor, !baseActors.contains(actor) {
            actorUses[actor, default: 0] += 1
            if actorUses[actor] == 1 {
                actor.strings.forEach { use($0, by: 1) }
            }
        }
        if let string {
            use(string, by: 1)
        }
    }

    /// Takes one record out of the count, with its actor and strings once nothing else names them.
    private mutating func remove(actor: ActorName?, string: TableString?, section: TableSection) {
        counts[section, default: 0] -= 1
        if let actor, let uses = actorUses[actor] {
            if uses == 1 {
                actorUses[actor] = nil
                actor.strings.forEach { use($0, by: -1) }
            } else {
                actorUses[actor] = uses - 1
            }
        }
        if let string {
            use(string, by: -1)
        }
    }

    /// Counts a use of a string the policy does not name, and its bytes in the pool while anything uses it.
    private mutating func use(_ string: TableString, by change: Int) {
        guard !baseStrings.contains(string) else { return }
        let uses = stringUses[string, default: 0] + change
        if uses == 0 {
            stringUses[string] = nil
            extraStringBytes -= 2 + string.bytes.count
        } else {
            if uses == 1, change > 0 {
                extraStringBytes += 2 + string.bytes.count
            }
            stringUses[string] = uses
        }
    }
}
