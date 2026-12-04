// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Who each process is, as already read, so that a pass makes one call for a process it knows: its counters.
///
/// An entry is used only for the process it was read for: the same pid, started at the same moment (a pid given to a
/// new process starts later), and still running the same executable (a process keeps its pid and start time when it
/// starts another program, and then gets a new name and path).
struct ProcessIdentityCache: Sendable {
    struct Entry: Sendable, Hashable {
        /// When the process started, in Mach time units, from its counters.
        let started: UInt64
        /// The executable's UUID, from its counters.
        let executable: UUID
        let key: ProcessKey
        let name: Observed<ObservedString>
        var path: Observed<ObservedString>
        var app: AppBundle?
    }

    private var entries: [Int32: Entry] = [:]

    /// How many processes are held.
    var count: Int {
        entries.count
    }

    /// What is held for the process now running under `pid`, or `nil` when it is not the one held.
    func entry(for pid: Int32, started: UInt64, executable: UUID) -> Entry? {
        guard let entry = entries[pid], entry.started == started, entry.executable == executable else { return nil }
        return entry
    }

    /// Holds what was read for the process under `pid`.
    mutating func store(_ entry: Entry, for pid: Int32) {
        entries[pid] = entry
    }

    /// Drops every pid not in `pids`.
    mutating func keep(only pids: Set<Int32>) {
        entries = entries.filter { pids.contains($0.key) }
    }
}
