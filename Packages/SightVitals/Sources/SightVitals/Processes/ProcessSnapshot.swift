// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// What one pass over the process list found: each readable process's figures, the same added up per app, and how
/// much of the machine's CPU time no process read accounts for.
///
/// It says whose processes it covers (`scope`) and how many it could not read (`coverage`). A list made from it is a
/// list of those processes only, never of every process on the Mac.
public struct ProcessSnapshot: Sendable, Codable, Hashable {
    /// When the pass began, on the Mac's clock.
    public let time: Date
    /// Whose processes the reader could measure.
    public let scope: ProcessUsageScope
    /// How many processes were listed, read, not readable, and ended during the pass.
    public let coverage: ProcessCoverage
    /// Every process read, ordered by pid and then start time.
    public let processes: [ProcessUsage]
    /// The processes grouped by app bundle, ordered by their first member's pid and start time.
    public let groups: [ProcessGroup]
    /// The machine's busy CPU time per second, in cores, that no process read here accounts for: other accounts'
    /// processes, the person's processes that started or ended between two passes, and the kernel
    /// (docs/engineering/vitals/processes.md §3.4). Unknown on the first pass and after a hole.
    public let unattributedCPU: Observed<Double>

    /// Makes a snapshot.
    public init(
        time: Date,
        scope: ProcessUsageScope,
        coverage: ProcessCoverage,
        processes: [ProcessUsage],
        groups: [ProcessGroup],
        unattributedCPU: Observed<Double>
    ) {
        self.time = time
        self.scope = scope
        self.coverage = coverage
        self.processes = processes
        self.groups = groups
        self.unattributedCPU = unattributedCPU
    }

    /// The `count` processes with the largest known figure for a measure.
    public func topProcesses(_ count: Int, by measure: ProcessMeasure) -> ProcessRanking<ProcessUsage> {
        .top(count, of: processes, value: { $0.value(of: measure) }, order: \.key)
    }

    /// The `count` apps and lone processes with the largest known figure for a measure.
    public func topGroups(_ count: Int, by measure: ProcessMeasure) -> ProcessRanking<ProcessGroup> {
        .top(count, of: groups, value: { $0.value(of: measure) }, order: { $0.processes.first ?? Self.lastKey })
    }

    /// A process's figures, or `nil` when it was not read in this pass.
    public func process(_ key: ProcessKey) -> ProcessUsage? {
        processes.first { $0.key == key }
    }

    /// Orders a group with no member, which a snapshot never holds, after every other.
    private static let lastKey = ProcessKey(pid: .max, startMicroseconds: .max)
}
