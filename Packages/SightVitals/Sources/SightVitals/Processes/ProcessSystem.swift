// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import SightCore

/// The system calls one pass makes, so that a pass can run on a scripted process list in tests.
protocol ProcessSystem: Sendable {
    /// The pid of every process, or `nil` when the list could not be read.
    func processIDs() -> [Int32]?
    /// The pid of every process whose effective user is `user`, or `nil` when the list could not be read.
    func processIDs(ofUser user: uid_t) -> [Int32]?
    /// Who a process is: its key and name.
    func identity(of pid: Int32) -> ProcessLookup<ProcessIdentity>
    /// A process's resource counters.
    func usage(of pid: Int32) -> ProcessLookup<ProcessResourceUsage>
    /// A process's executable path.
    func executablePath(of pid: Int32) -> ProcessLookup<String>
    /// Every core's CPU ticks, or `nil` when the system did not give them.
    func coreTicks() -> [CPUTicks]?
    /// The time now, on the clocks a pass needs.
    func now() -> ProcessPassTime
}

/// What asking the system about one process gave.
enum ProcessLookup<Value: Sendable>: Sendable {
    /// The answer.
    case found(Value)
    /// The system refused: the process belongs to another account (`EPERM`).
    case refused
    /// There is no such process any more (`ESRCH`).
    case gone
    /// Any other failure.
    case failed
}

/// Who a process is.
struct ProcessIdentity: Sendable, Hashable {
    /// Its pid and start time.
    let key: ProcessKey
    /// The name the kernel keeps for it, unknown when it is not text.
    let name: Observed<String>
    /// Whether it has ended and is waiting for its parent to collect it.
    let isZombie: Bool
}

/// A process's resource counters, in base units, and what tells one process from another under the same pid.
struct ProcessResourceUsage: Sendable, Hashable {
    /// User and system CPU time, in nanoseconds.
    let cpuTime: UInt64
    /// Physical memory footprint, in bytes.
    let footprint: UInt64
    /// Bytes read.
    let diskRead: UInt64
    /// Bytes written.
    let diskWritten: UInt64
    /// The CPU's energy, in nanojoules.
    let energy: UInt64
    /// When the process started, in Mach time units since the Mac started. Two processes never share a pid and this.
    let started: UInt64
    /// Whether the process has ended and is waiting for its parent to collect it.
    let hasExited: Bool
    /// The UUID of the executable the process is running, which changes when it starts another program.
    let executable: UUID
}
