// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
import SightSampling

/// The sampling provider's process reader on this Mac: every process of every account, with its key, parent, owner,
/// program's path and short name, and the working folder of the person's own processes (architecture §16.9).
///
/// The rules are `ProcessRead`'s: gone only when the process has exited; refused only when its key could not be read;
/// the owner read with the key; the parent's key read in one step. It never reads arguments or environment values,
/// and logs nothing.
public struct LiveProcessReader: ProcessReader {
    let read: ProcessRead<LiveProcessCalls>

    /// Makes a reader for a person whose processes run as `personUserID`: only theirs have their working folder read.
    public init(personUserID: UInt32) {
        read = ProcessRead(calls: LiveProcessCalls(), personUserID: personUserID)
    }

    /// The account this process runs as, which is the person's: the effective user, as the vitals process reader
    /// takes it.
    public static var currentUserID: UInt32 {
        geteuid()
    }

    public func readProcessList() -> Result<ProcessList, ReadFailure> {
        read.list()
    }

    public func scanProcesses(comparedWith baseline: ProcessBaseline?) -> Result<ProcessScan, ReadFailure> {
        read.scan(comparedWith: baseline)
    }

    public func readProcess(_ pid: Int32) -> ProcessReading {
        read.process(pid)
    }

    public func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure> {
        read.children(of: process)
    }
}
