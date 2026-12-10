// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The seam behind which the sampling provider lists processes and reads their facts.
///
/// The live reader is `LiveProcessReader` (`libproc` and `sysctl`); tests use scripted readers. Each call returns
/// plain values and says, in its result, what it could not read and why: `gone` only when the process has exited,
/// `refused` only when its key could not be read. A reader never reads a process's arguments or environment, and
/// never logs what it read.
public protocol ProcessReader: Sendable {
    /// Every process the system lists now, each with what could be read of it, or why the list could not be read.
    func readProcessList() -> Result<ProcessList, ReadFailure>

    /// Every process the system lists now, as `readProcessList()` reads it: each read whole, or, with a `baseline`
    /// from an earlier scan, compared with it through a cheaper record and read whole only if new or changed. The
    /// scan's baseline is the one to compare the next with.
    func scanProcesses(comparedWith baseline: ProcessBaseline?) -> Result<ProcessScan, ReadFailure>

    /// One process, read on its own: for a child the fork watch has just found.
    func readProcess(_ pid: Int32) -> ProcessReading

    /// The pids of a process's children as the system lists them now, or why they could not be listed. `gone` when
    /// the pid no longer belongs to this process.
    func readChildren(of process: ProcessKey) -> Result<[Int32], ReadFailure>
}
