// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// What a process's records said before the one the table holds, worked out from all of them at once.
extension PlainProcessTable {
    /// The programs a process left and whether that is all, or `nil` if the table does not hold it: of any two records
    /// one after the other, the first one's program if a fact it knew is another in the second; each different program
    /// once, the first four of them; and not all when there was a fifth, or when a known parent gave way to another.
    func past(of key: ProcessKey) -> (programs: [Program], isWhole: Bool)? {
        guard all[key] != nil, !lettingGo.contains(key), let said = said[key] else { return nil }
        let steps = zip(said, said.dropFirst())
        var left: [Program] = []
        for (before, after) in steps {
            let gaveWay = before.executablePath.isKnown && before.executablePath != after.executablePath
                || before.signing.isKnown && before.signing != after.signing
            let isNew = !left.contains { $0.path == before.executablePath && $0.signing == before.signing }
            if gaveWay, isNew {
                left.append(Program(path: before.executablePath, signing: before.signing))
            }
        }
        let keptItsParent = steps.allSatisfy { !$0.parent.isKnown || $0.parent == $1.parent }
        return (Array(left.prefix(4)), left.count <= 4 && keptItsParent)
    }

    /// Whether a table says the same of the past of every process this one holds, and that it keeps nothing of one that
    /// this one let go.
    func agreesOnPasts(with table: ProcessTableState) -> Bool {
        all.keys.allSatisfy { key in
            let theirs = table.past(of: key)
            guard let mine = past(of: key) else { return theirs == .notKept }
            return theirs.isWhole == mine.isWhole && theirs.programs.count == mine.programs.count
                && zip(theirs.programs, mine.programs).allSatisfy { kept, plain in
                    kept.executablePath == plain.path && kept.signing == plain.signing
                }
        }
    }
}
