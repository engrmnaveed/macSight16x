// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightPolicy

/// What the table's history says, read from its records alone: whether an actor, or this Mac as a whole, has already
/// reached a name (policy-engine §8.2, §8.7). The evaluator's pull request (M3-02) reuses it as its reference for "new
/// for this actor" and "new for this Mac".
extension TableReference {
    /// One record of the history: a service, a registrable domain or an exact host, as text.
    struct KnownRecord: Hashable {
        let kind: TableKnownName.Kind
        let text: String
    }

    /// The records of one actor's history, or of this Mac's for `nil`.
    func knownRecords(of actor: ActorRef?) -> Set<KnownRecord> {
        let place = actor.flatMap { wanted in
            table.actors.indices.first { Self.actor(table, UInt32($0)) == wanted }.map { UInt32($0) }
        }
        if actor != nil, place == nil {
            return []
        }
        let owner = place ?? TableLimits.wholeMac
        return Set(table.knownNames.filter { $0.actor == owner }.map {
            KnownRecord(kind: $0.kind, text: CompileCase.text(table, $0.string))
        })
    }

    /// Whether the history covers a host, as the evaluator must read it. A registrable-domain record covers the name
    /// and every name under it, so the walk goes up from the name through each parent; an exact-host record covers
    /// only that name, and nothing walks up from one.
    func knows(host: String, among records: Set<KnownRecord>) -> Bool {
        if records.contains(KnownRecord(kind: .host, text: host)) {
            return true
        }
        var name = Substring(host)
        while true {
            if records.contains(KnownRecord(kind: .registrableDomain, text: String(name))) {
                return true
            }
            guard let dot = name.firstIndex(of: ".") else { return false }
            name = name[name.index(after: dot)...]
        }
    }
}
