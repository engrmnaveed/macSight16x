// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the process reader read whole at its latest reads, for a cheaper look to compare with (architecture §16.9).
///
/// For each listed pid it keeps the facts of the process's last whole read and the cheap record that confirmed them,
/// when that read got every fact it reads: a process read in part is read whole again at the next look, so a
/// comparison never keeps a fact a whole read could not get. Its contents are the reader's own; the provider only hands
/// it back, so it holds no more than the latest list.
public struct ProcessBaseline: Sendable, Equatable {
    /// One process's last whole read.
    struct Entry: Sendable, Equatable {
        var facts: ProcessFacts
        /// The cheap record that confirmed the read: the parent's pid, the owner and the short name, and the start
        /// time where the system gave it.
        var record: ProcessRecheck

        /// Whether the read got every fact it reads: none is `notReported`.
        var isWhole: Bool {
            facts.parent != .unknown(.notReported) && facts.executablePath != .unknown(.notReported)
                && facts.programIdentifier != .unknown(.notReported) && facts.name != .unknown(.notReported)
                && facts.workingDirectory != .unknown(.notReported) && facts.ownerUserID != .unknown(.notReported)
        }
    }

    var entries: [Int32: Entry] = [:]

    /// Makes an empty baseline, with which every process is read whole.
    public init() {}

    /// How many processes it holds.
    public var count: Int {
        entries.count
    }
}

/// One read of every listed process: the list, the baseline for the next comparison, and how each process was read.
public struct ProcessScan: Sendable, Equatable {
    /// Every process listed, each with what could be read of it.
    public var list: ProcessList

    /// What the next comparison compares with.
    public var baseline: ProcessBaseline

    /// How many listed processes were read whole: all of them in a whole scan; in a comparison, those new or changed.
    public var readWhole: Int

    /// How many listed processes a comparison found unchanged and took from the baseline.
    public var unchanged: Int

    /// Makes a scan.
    public init(list: ProcessList, baseline: ProcessBaseline, readWhole: Int, unchanged: Int) {
        self.list = list
        self.baseline = baseline
        self.readWhole = readWhole
        self.unchanged = unchanged
    }
}
