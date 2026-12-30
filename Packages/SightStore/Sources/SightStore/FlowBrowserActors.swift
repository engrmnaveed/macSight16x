// SPDX-License-Identifier: Apache-2.0

import GRDB
import SightActorsCore
import SightCore
import SightFlows

/// Finds the stored apps and programs that are in a place on a list of browsers, and which of the processes that
/// connected for them are the browser's (store.md §15.8).
///
/// That one is in a listed place does not say that all it did is the browser's: somebody can have put a program there,
/// or have had the browser start one. So each process is asked about by the rule the pipeline and the writer ask.
enum FlowBrowserActors {
    /// An app or a program in a listed place.
    struct Listed {
        /// Its row.
        let id: Int64
        let key: ActorKey
        /// Whether its key is of a kind this version knows. If not, it may be an app's.
        fileprivate let isKindKnown: Bool

        /// Whether its row is that of a program which is not the browser's. In an app the pipeline alone gives a row to
        /// a program by its path, and only to such a one: to the session seam whatever is in an app is that app.
        ///
        /// In a folder that is not called an app the seam names the browser's own programs by their paths too. Nothing
        /// says whose such a row is, so it goes the app's way: in doubt less is kept (store.md §15.8).
        var isPrograms: Bool {
            guard isKindKnown, key.kind == .programPath, let path = String(validating: key.payload, as: UTF8.self)
            else { return false }
            return OwnProgram.isInApp(programAt: ObservedString(path))
        }
    }

    /// Which of the processes that connected for one of them, and left where, are cleared.
    enum Covered {
        /// Every one, with whatever else is stored of where it connected.
        case all
        /// Only these, since others are known to be somebody else's.
        case some([Int64])
    }

    /// Those in the places of a list. One whose key cannot be read is no path that a list could hold. What is damaged
    /// beside the path hides none.
    static func listed(by browsers: BrowserList, in connection: Database) throws -> [Listed] {
        try FlowRow.read(connection.cachedStatement(sql: StoreSQL.scrubActors), [:]) { row in
            guard let key = try row.actorPlace(), browsers.holds(key) else { return nil }
            let kind: ActorKey.Kind? = try row.codedIfKnown("actor_key_kind")
            return try Listed(id: row.value("id"), key: key, isKindKnown: kind != nil)
        }
    }

    /// Asks the list about each process that has a connection of an actor's with its far end.
    ///
    /// Goes whole: an app of which none is known to be somebody else's, as every honest browser; an actor that nobody
    /// can say what it is; and one with a connection that names no process, since nothing would find that by one.
    static func covered(
        of actor: Listed,
        by browsers: BrowserList,
        in connection: Database
    ) throws -> Covered {
        guard actor.isKindKnown else { return .all }
        var covered: [Int64] = []
        var (isAnyKept, isAnyUnnamed) = (false, false)
        try FlowRow.forEach(connection.cachedStatement(sql: StoreSQL.actorProcesses), ["actor": actor.id]) { row in
            guard let process: Int64 = try row.optional("id") else {
                isAnyUnnamed = true
                return
            }
            if try StoredProgram(row).isKept(by: { browsers.keepsFarEnds(of: $0, storedFor: actor.key) }) {
                isAnyKept = true
            } else {
                covered.append(process)
            }
        }
        return isAnyUnnamed || !(isAnyKept || actor.isPrograms) ? .all : .some(covered)
    }
}
