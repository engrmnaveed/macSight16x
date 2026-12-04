// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// Measures how far the tick-based machine figure strays, to set the tolerance for a leftover below zero. It reads
/// for minutes, so only when asked for:
///
///     SIGHT_MEASURE=processes-tolerance swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightVitals --filter ProcessToleranceTests
///
/// Passes are 2 s apart, as while a list is watched. `SIGHT_MEASURE_PASSES` sets how many (150 by default). For each
/// pair it records the leftover before any tolerance is applied, and how far the ticks counted on every core stray
/// from the wall time between the passes (100 ticks a second a core). Only figures are printed. The figures in
/// docs/engineering/vitals/processes.md §4.3 come from this test, run on a quiet Mac and under a load of one's own.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "processes-tolerance"))
struct ProcessToleranceTests {
    static var passes: Int {
        ProcessInfo.processInfo.environment["SIGHT_MEASURE_PASSES"].flatMap(Int.init) ?? 150
    }

    @Test func `the tick-based figure strays little`() async throws {
        let reader = LibprocProcessReader()
        var previous = try await reader.read()
        var remainders: [Double] = []
        var strays: [Double] = []
        var tolerances: [Double] = []
        for _ in 0 ..< Self.passes {
            try await Task.sleep(for: .seconds(2))
            let current = try await reader.read()
            defer { previous = current }
            guard let seconds = current.time.seconds(since: previous.time),
                  let busy = ProcessCPUBalance.busy(from: previous.coreTicks, to: current.coreTicks)
            else { continue }
            let snapshot = ProcessSnapshotBuilder.snapshot(
                previous: previous,
                current: current,
                context: SampleContext(time: .now, sincePrevious: .seconds(2), isContinuous: true)
            )
            let attributed = snapshot.processes.reduce(0.0) { sum, process in
                if case let .known(cores) = process.cpu {
                    sum + cores
                } else {
                    sum
                }
            }
            remainders.append(busy.cores - attributed)
            // Ticks counted on every core against the wall time, in cores: zero when the ticks keep time exactly.
            let expected = seconds * 100 * Double(busy.coreCount)
            strays.append((Double(busy.totalTicks) - expected) / (seconds * 100))
            tolerances.append(ProcessCPUBalance.tolerance(cores: busy.coreCount, totalTicks: busy.totalTicks))
        }
        print("Pairs \(remainders.count), 2 s apart")
        print(Self.row("Leftover before tolerance, cores", remainders))
        print(Self.row("Ticks against wall time, cores", strays))
        print(Self.row("|Ticks against wall time|, cores", strays.map(abs)))
        print(Self.row("Tolerance in force, cores", tolerances))
        #expect(!remainders.isEmpty)
    }

    static func row(_ label: String, _ values: [Double]) -> String {
        let sorted = values.sorted()
        func at(_ share: Double) -> Double {
            sorted.isEmpty ? .nan : sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * share))]
        }
        return String(
            format: "| %@ | %.4f | %.4f | %.4f | %.4f | %.4f |",
            label, at(0), at(0.01), at(0.5), at(0.99), at(1)
        )
    }
}
