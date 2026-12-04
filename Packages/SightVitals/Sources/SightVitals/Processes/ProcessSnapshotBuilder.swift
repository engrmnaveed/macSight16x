// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Turns two passes into a snapshot: each process's rates over the interval between them, the groups, and the CPU
/// time left unattributed.
///
/// A rate needs the same process in both passes (the same pid and start time, so a pid given to a new process starts
/// a new history), an interval with nothing between the passes, and a counter that did not go backwards. Otherwise it
/// is unknown, never zero, and the next pass measures from this one.
enum ProcessSnapshotBuilder {
    static func snapshot(previous: ProcessPass?, current: ProcessPass, context: SampleContext) -> ProcessSnapshot {
        let seconds = previous == nil ? nil : context.continuousElapsed.map(\.timeInterval)
            .flatMap { $0 > 0 ? $0 : nil }
        let earlier: [ProcessKey: ProcessCounters] = seconds == nil ? [:] : Dictionary(
            (previous?.processes ?? []).map { ($0.key, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let processes = current.processes
            .sorted { $0.key.precedes($1.key) }
            .map { usage(of: $0, earlier: earlier[$0.key], seconds: seconds) }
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
            groups: ProcessGrouping.groups(
                of: processes,
                earlier: seconds == nil ? nil : previous?.processes
            ),
            unattributedCPU: ProcessCPUBalance.unattributed(
                from: previous?.coreTicks,
                to: current.coreTicks,
                attributed: attributed,
                isContinuous: seconds != nil
            )
        )
    }

    /// One process's figures.
    static func usage(of counters: ProcessCounters, earlier: ProcessCounters?, seconds: Double?) -> ProcessUsage {
        func rate(_ counter: KeyPath<ProcessCounters, UInt64>, scale: Double = 1) -> Observed<Double> {
            guard let earlier, let seconds else { return .unknown(.notReported) }
            let old = earlier[keyPath: counter]
            let new = counters[keyPath: counter]
            guard new >= old else { return .unknown(.notReported) }
            return .known(Double(new - old) * scale / seconds)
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
