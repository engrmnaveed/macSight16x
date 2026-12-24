// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension ProcessTable {
    /// The records the table holds of a process and of those above it: its own first, and then each one's parent.
    /// Empty when the table does not hold the process.
    ///
    /// It goes up as the resolver does: a record is found by its full key, a parent started strictly before its child,
    /// `launchd` is known by its pid and is not among them, and at most `LineageResolver.depthLimit` links are
    /// followed. It ends at the first parent the table does not hold, and does not say why it ended.
    ///
    /// These are the latest records, not an answer: nothing here says whether a session above the process was worked
    /// out since they came.
    func records(along process: ProcessKey) -> [ObservedProcess] {
        guard var current = record(process) else { return [] }
        var records = [current]
        while records.count <= Walk.linkLimit,
              case let .parent(key) = Walk.parentLink(of: current, in: self), let parent = record(key)
        {
            records.append(parent)
            current = parent
        }
        return records
    }
}
