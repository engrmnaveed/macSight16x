// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Turns two passes into a snapshot: each process's rates over the interval between them, the groups, and the CPU
/// time left unattributed.
///
/// The interval is the time between the two passes as each took it with its ticks, so a pass that ran late does not
/// skew the rates; whether anything came between the two is the sampler's to say (`SampleContext.isContinuous`).
/// A rate needs the same process in both passes (the same pid and start time, so a pid given to a new process starts
/// a new history) and a counter that did not go backwards. A process seen for the first time has a rate only when it
/// started after the previous pass: then everything it counted happened in the interval. Otherwise a rate is
/// unknown, never zero, and the next pass measures from this one.
enum ProcessSnapshotBuilder {
    static func snapshot(previous: ProcessPass?, current: ProcessPass, context: SampleContext) -> ProcessSnapshot {
        let interval = previous.flatMap { previous in
            context.isContinuous ? current.time.seconds(since: previous.time).map { (previous, $0) } : nil
        }
        let earlier: [ProcessKey: ProcessCounters] = interval.map { previous, _ in
            Dictionary(previous.processes.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        } ?? [:]
        let ordered = current.processes.sorted { $0.key.precedes($1.key) }
        let processes = ordered.map { counters in
            usage(
                of: counters,
                earlier: earlier[counters.key],
                interval: interval.map { previous, seconds in (since: previous.time.absolute, seconds: seconds) }
            )
        }
        let identified = zip(processes, ordered.lazy.map(ProcessGrouping.id(of:)))
        let attributed = processes.reduce(0.0) { sum, process in
            if case let .known(cores) = process.cpu {
                sum + cores
            } else {
                sum
            }
        }
        return ProcessSnapshot(
            time: context.time,
            scope: current.scope,
            coverage: current.coverage,
            processes: processes,
            groups: ProcessGrouping.groups(of: identified, earlier: interval?.0.processes),
            unattributedCPU: ProcessCPUBalance.unattributed(
                from: previous?.coreTicks,
                to: current.coreTicks,
                attributed: attributed,
                isContinuous: interval != nil
            )
        )
    }

    /// One process's figures. `interval` is when the previous pass began, in Mach absolute time, and the seconds
    /// since, or `nil` when the rates of this pass cannot be known.
    static func usage(
        of counters: ProcessCounters,
        earlier: ProcessCounters?,
        interval: (since: UInt64, seconds: Double)?
    ) -> ProcessUsage {
        func rate(_ counter: KeyPath<ProcessCounters, UInt64>, scale: Double = 1) -> Observed<Double> {
            guard let interval else { return .unknown(.notReported) }
            let new = counters[keyPath: counter]
            let change: UInt64
            if let earlier {
                let old = earlier[keyPath: counter]
                guard new >= old else { return .unknown(.notReported) }
                change = new - old
            } else if counters.started > interval.since {
                change = new
            } else {
                return .unknown(.notReported)
            }
            return .known(Double(change) * scale / interval.seconds)
        }
        return ProcessUsage(
            key: counters.key,
            name: counters.name,
            path: counters.path,
            app: counters.app,
            cpu: rate(\.cpuTime, scale: 1e-9),
            memory: .known(Double(counters.footprint)),
            diskRead: rate(\.diskRead),
            diskWrite: rate(\.diskWritten),
            energy: rate(\.energy, scale: 1e-9)
        )
    }
}
