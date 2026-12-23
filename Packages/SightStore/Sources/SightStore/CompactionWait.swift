// SPDX-License-Identifier: Apache-2.0

import SightFlows

/// How long an owed compaction waits, and why the last could not run (store.md §15.8).
struct CompactionWait {
    /// The longest wait after one that could not run and is owed for something that was cleared. After one failure it
    /// is as long as the first (`FlowStore.compactionInterval`), and after each more twice as long.
    static let longest = Duration.seconds(3600)

    /// The wait after one that could not run and is owed for age alone. What went was overwritten where it was, and
    /// the few copies left of it are no reason to keep at a Mac that has no room.
    static let byAge = Duration.seconds(86400)

    /// Why the last one could not run, until one does.
    private(set) var failure: FlowCompactionFailure?

    /// What that one was owed for, and how often in a row it has failed.
    private var reason: CompactionReason?
    private var failures = 0

    /// Notes that one could not run.
    mutating func failed(_ failure: FlowCompactionFailure, owedFor reason: CompactionReason?) {
        failures = reason == self.reason ? failures + 1 : 1
        self.reason = reason
        self.failure = failure
    }

    /// How long one that is owed for a reason waits from now.
    func next(for reason: CompactionReason) -> Duration {
        guard failure != nil, reason == self.reason else { return FlowStore.compactionInterval }
        guard reason == .cleared else { return Self.byAge }
        return (1 ..< failures).reduce(FlowStore.compactionInterval) { wait, _ in min(wait * 2, Self.longest) }
    }
}
