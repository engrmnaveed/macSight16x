// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The system calls the live process reader makes, each returning plain values or why it could not read.
///
/// The live calls (`libproc` and `sysctl`) are in `Live/`; the rules that make one reading of a process from them are
/// pure (`ProcessRead`), so they are tested on scripted calls. Nothing here reads a process's arguments or
/// environment.
protocol ProcessCalls: Sendable {
    /// Every pid the system lists now, and whether the list holds them all.
    func processIDs() -> Result<PIDList, ReadFailure>

    /// The kernel's record of the process on `pid` now, with its key: `gone` when no process holds the pid.
    func record(of pid: Int32) -> Result<KernelProcessRecord, ReadFailure>

    /// A cheaper record of the process on `pid` now, read to confirm the first: its start time where the system gives
    /// it to this process, its parent's pid, owner and short name, and whether it has exited.
    func recheck(of pid: Int32) -> Result<ProcessRecheck, ReadFailure>

    /// The bytes of the path of the program the process on `pid` runs, as the system gives them.
    func executablePath(of pid: Int32) -> Result<[UInt8], ReadFailure>

    /// The bytes of the path of the folder the process on `pid` works in. Asked only for the person's processes.
    func workingDirectory(of pid: Int32) -> Result<[UInt8], ReadFailure>

    /// The pids of the processes whose parent is the process on `pid` now.
    func childIDs(of pid: Int32) -> Result<[Int32], ReadFailure>
}

/// The pids the system listed, and whether the list holds every process it had.
struct PIDList: Sendable, Hashable {
    var pids: [Int32]
    var isComplete: Bool
}

/// What one read of the kernel's record of a process gives: its key, its parent's pid, its owner and its short name,
/// read together, and whether it has exited.
struct KernelProcessRecord: Sendable, Hashable {
    /// The pid and the start time, as the kernel reports them.
    var key: ProcessKey

    /// The pid of its parent now.
    var parentPID: Int32

    /// The account it runs as (the effective user).
    var ownerUserID: UInt32

    /// The bytes of its short name, up to the first zero. The kernel cuts it at 16 bytes. Untrusted.
    var name: [UInt8]

    /// Whether it has exited: a zombie waiting for its parent, or a process working on exiting. Such a process reads
    /// as gone at every read, whatever another call says of it.
    var hasExited: Bool
}

/// The confirming read of a process: what its kernel record says now, with its start time only where the cheaper
/// call gives it (the person's own processes).
struct ProcessRecheck: Sendable, Hashable {
    /// The start time, or `nil` when the call used gives none (other accounts' processes).
    var startMicroseconds: Int64?
    var parentPID: Int32
    var ownerUserID: UInt32
    var name: [UInt8]
    var hasExited: Bool
}
