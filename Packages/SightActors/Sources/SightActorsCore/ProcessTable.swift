// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The process records the lineage resolver reads. Records are found by their full key, never by pid alone.
public protocol ProcessTable {
    /// The record for this process, or `nil` if the table has none.
    func process(_ key: ProcessKey) -> ObservedProcess?

    /// Whether `earlier` started strictly before `later`.
    ///
    /// The resolver accepts a parent, or a responsible process, only if it started before the process that
    /// names it. That one rule turns away reused pids and loops in bad records. The default compares the start
    /// times in the keys, which come from the wall clock: if the clock is set back, a child can look older than
    /// its parent, and the walk stops with `WalkEnd.parentNotOlder`. The answer is then incomplete, never a
    /// wrong session. A table that can order processes without the wall clock supplies its own comparison.
    func started(_ earlier: ProcessKey, before later: ProcessKey) -> Bool

    /// What the table saw of this process that its record no longer says: the programs it left.
    ///
    /// The default is that nothing is kept. After a change of registry file, an answer of no session below a process
    /// that may have been read under the file used before then stays in doubt.
    func past(of key: ProcessKey) -> ProcessPast
}

public extension ProcessTable {
    /// Compares the start times in the keys, which come from the wall clock.
    func started(_ earlier: ProcessKey, before later: ProcessKey) -> Bool {
        earlier.startMicroseconds < later.startMicroseconds
    }

    /// Nothing is kept.
    func past(of _: ProcessKey) -> ProcessPast {
        .notKept
    }

    /// Whether the table holds the process and the provider has not seen it exit.
    ///
    /// A session can outlive its root: tell a session whose root has exited by asking this about the root.
    func isRunning(_ key: ProcessKey) -> Bool {
        guard let record = record(key) else { return false }
        return record.exit == nil
    }
}

extension ProcessTable {
    /// The record for this process, only if the table returns the record of that very process: the same pid
    /// and the same start time. Anything else counts as not found.
    func record(_ key: ProcessKey) -> ObservedProcess? {
        guard let record = process(key), record.key == key else { return nil }
        return record
    }
}
