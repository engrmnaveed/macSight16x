// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// A matching pid, start and executable UUID usually save three calls. Copies can share a UUID, so never
/// reuse an entry that could put a process in the macOS row.
struct ProcessIdentityCache: Sendable {
    struct Entry: Sendable, Hashable {
        /// When the process started, in Mach time units, from its counters.
        let started: UInt64
        /// The executable's UUID, from its counters.
        let executable: UUID
        let key: ProcessKey
        let name: Observed<ObservedString>
        let path: Observed<ObservedString>
        let app: AppBundle?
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
        guard case let .known(path) = entry.path, entry.app != nil || ProcessLocation(path) == .other else {
            entries[pid] = nil
            return
        }
        entries[pid] = entry
    }

    /// Drops every pid not in `pids`.
    mutating func keep(only pids: Set<Int32>) {
        entries = entries.filter { pids.contains($0.key) }
    }
}
