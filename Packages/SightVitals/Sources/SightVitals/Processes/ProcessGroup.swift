// SPDX-License-Identifier: Apache-2.0

import SightCore

/// An app's processes, the macOS services or one lone process, with their figures added up.
///
/// A rate is known only when every member's rate is known and no process that was in the group at the previous pass
/// has gone. A process moving into or out of macOS leaves both groups without rates for that interval.
/// Memory is a level, so it is the sum of the members' footprints now. Footprints count memory shared between
/// processes once in each, so the sum can be more than the app holds.
public struct ProcessGroup: Sendable, Codable, Hashable {
    /// What the group is.
    public let id: ProcessGroupID
    /// The app bundle, or `nil` for a process outside any bundle.
    public let app: AppBundle?
    /// The member processes, ordered by pid and then start time.
    public let processes: [ProcessKey]
    /// CPU time per second of every member, in cores.
    public let cpu: Observed<Double>
    /// The sum of the members' physical memory footprints, in bytes.
    public let memory: Observed<Double>
    /// Bytes per second read from storage for the members.
    public let diskRead: Observed<Double>
    /// Bytes per second the members wrote to files.
    public let diskWrite: Observed<Double>
    /// The CPU's energy per second for every member, in watts.
    public let energy: Observed<Double>

    /// Makes a group's figures.
    public init(
        id: ProcessGroupID,
        app: AppBundle?,
        processes: [ProcessKey],
        cpu: Observed<Double>,
        memory: Observed<Double>,
        diskRead: Observed<Double>,
        diskWrite: Observed<Double>,
        energy: Observed<Double>
    ) {
        self.id = id
        self.app = app
        self.processes = processes
        self.cpu = cpu
        self.memory = memory
        self.diskRead = diskRead
        self.diskWrite = diskWrite
        self.energy = energy
    }

    /// Groups figures that already cover a whole interval, with no previous members missing.
    public static func groups(forCompleteInterval processes: [ProcessUsage]) -> [ProcessGroup] {
        let identified = processes.sorted { $0.key.precedes($1.key) }.lazy.map { process in
            (process, ProcessGrouping.id(key: process.key, app: process.app, path: process.path))
        }
        return ProcessGrouping.groups(of: identified, earlier: [])
    }

    /// The figure a list is ordered by.
    public func value(of measure: ProcessMeasure) -> Observed<Double> {
        measure.value(cpu: cpu, memory: memory, diskRead: diskRead, diskWrite: diskWrite, energy: energy)
    }
}

/// Names a row independently of its display name and the current members of a group.
public enum ProcessGroupID: Sendable, Codable, Hashable {
    /// Readable services in system locations outside any app.
    case macOS
    /// Every process whose executable is inside the app bundle at this path.
    case app(ObservedString)
    /// One process that is not inside any app bundle.
    case process(ProcessKey)
}
