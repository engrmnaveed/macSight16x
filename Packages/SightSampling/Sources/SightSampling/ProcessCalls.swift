// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The system calls the live process reader makes, each returning plain values or why it could not read.
///
/// The live calls (`libproc` and `sysctl`) are in `Live/`; the rules that make one reading of a process from them are
/// pure (`ProcessRead`), so they are tested on scripted calls. Nothing here reads a process's arguments or
/// environment.
package protocol ProcessCalls: Sendable {
    /// The pid of the process making the calls: a list that does not hold it is not a list of what runs.
    func readerPID() -> Int32

    /// Every pid the system lists now, and whether the list holds them all.
    func processIDs() -> Result<PIDList, ReadFailure>

    /// The kernel's record of the process on `pid` now, with its key: `gone` when no process holds the pid.
    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure>

    /// A cheaper record of the process on `pid` now, read to confirm the first: its start time where the system gives
    /// it to this process, its parent's pid, owner and short name, and whether it has exited.
    func recheck(of pid: Int32) -> Result<ProcessRecheck, ReadFailure>

    /// The cheapest record of the process on `pid` now, which the system gives for every account's processes: its
    /// parent's pid, owner and short name, and whether it has exited, with no start time.
    func shortRecord(of pid: Int32) -> Result<ProcessRecheck, ReadFailure>

    /// The bytes of the path of the program the process on `pid` runs, as the system gives them.
    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure>

    /// The identifier the program the process on `pid` runs was built with (its `LC_UUID`), zero for one built without:
    /// the system gives it whether or not the program's file is still there. Asked only for the person's processes.
    func programIdentifier(of pid: Int32) -> Result<UUID, ReadFailure>

    /// The bytes of the path of the folder the process on `pid` works in. Asked only for the person's processes.
    func workingDirectory(of pid: Int32) -> Result<[UInt8], ReadFailure>

    /// The pids of the processes whose parent is the process on `pid` now.
    func childIDs(of pid: Int32) -> Result<[Int32], ReadFailure>
}

/// The pids the system listed, and whether the list holds every process it had.
package struct PIDList: Sendable, Hashable {
    package var pids: [Int32]
    package var isComplete: Bool

    package init(pids: [Int32], isComplete: Bool) {
        self.pids = pids
        self.isComplete = isComplete
    }
}

/// What one read of the kernel's record of a process gives: its key, its parent's pid, its owner and its short name,
/// read together, and whether it has exited.
package struct KernelProcessRecord: Sendable, Hashable {
    /// The pid and the start time, as the kernel reports them.
    package var key: ProcessKey

    /// The pid of its parent now.
    package var parentPID: Int32

    /// The account it runs as (the effective user).
    package var ownerUserID: UInt32

    /// The bytes of its short name, up to the first zero. The kernel cuts it at 16 bytes. Untrusted.
    package var name: [UInt8]

    /// Whether it has exited: a zombie waiting for its parent, or a process working on exiting. Such a process reads
    /// as gone at every read, whatever another call says of it.
    package var hasExited: Bool

    package init(key: ProcessKey, parentPID: Int32, ownerUserID: UInt32, name: [UInt8], hasExited: Bool) {
        self.key = key
        self.parentPID = parentPID
        self.ownerUserID = ownerUserID
        self.name = name
        self.hasExited = hasExited
    }
}

/// The confirming read of a process: what its kernel record says now, with its start time only where the cheaper
/// call gives it (the person's own processes).
package struct ProcessRecheck: Sendable, Hashable {
    /// The start time, or `nil` when the call used gives none (other accounts' processes).
    package var startMicroseconds: Int64?
    package var parentPID: Int32
    package var ownerUserID: UInt32
    package var name: [UInt8]
    package var hasExited: Bool

    package init(startMicroseconds: Int64?, parentPID: Int32, ownerUserID: UInt32, name: [UInt8], hasExited: Bool) {
        self.startMicroseconds = startMicroseconds
        self.parentPID = parentPID
        self.ownerUserID = ownerUserID
        self.name = name
        self.hasExited = hasExited
    }
}
