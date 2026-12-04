// SPDX-License-Identifier: Apache-2.0

import SightCore

/// One process's use of the Mac over the interval since the previous pass.
///
/// Rates are unknown on a process's first pass, after anything came between two passes, and for a counter that went
/// backwards. Memory is a level, not a rate, so it is known from the first pass.
public struct ProcessUsage: Sendable, Codable, Hashable {
    /// The process: its pid and when it started.
    public let key: ProcessKey
    /// The name the kernel keeps for the process, at most 32 bytes, unknown when it is not text. Untrusted.
    public let name: Observed<ObservedString>
    /// The executable's path. Untrusted.
    public let path: Observed<ObservedString>
    /// The app bundle the executable is inside, or `nil` when it is not inside one.
    public let app: AppBundle?
    /// CPU time per second, user and system together: 1 is one core kept busy.
    public let cpu: Observed<Double>
    /// Physical memory footprint in bytes: what `top` shows as MEM.
    public let memory: Observed<Double>
    /// Bytes per second read from storage for the process. Reads the file cache answered are not counted.
    public let diskRead: Observed<Double>
    /// Bytes per second the process wrote to files, counted when written, before the system sends them to the drive.
    public let diskWrite: Observed<Double>
    /// The CPU's energy per second for this process, in watts, as the kernel estimates it (`ri_energy_nj`). Whether
    /// work on the GPU or other hardware is ever in it is not documented (docs/engineering/vitals/processes.md §3.3).
    public let energy: Observed<Double>

    /// Makes a process's figures.
    public init(
        key: ProcessKey,
        name: Observed<ObservedString>,
        path: Observed<ObservedString>,
        app: AppBundle?,
        cpu: Observed<Double>,
        memory: Observed<Double>,
        diskRead: Observed<Double>,
        diskWrite: Observed<Double>,
        energy: Observed<Double>
    ) {
        self.key = key
        self.name = name
        self.path = path
        self.app = app
        self.cpu = cpu
        self.memory = memory
        self.diskRead = diskRead
        self.diskWrite = diskWrite
        self.energy = energy
    }

    /// The figure a list is ordered by.
    public func value(of measure: ProcessMeasure) -> Observed<Double> {
        measure.value(cpu: cpu, memory: memory, diskRead: diskRead, diskWrite: diskWrite, energy: energy)
    }
}
