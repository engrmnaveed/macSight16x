// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Synchronization

/// What some transactions took: how many they were, all of them together, and the one that took the most.
struct Spending: CustomStringConvertible {
    private struct Cost {
        var time = Duration.zero
        var processor = 0.0
        var written: UInt64 = 0
    }

    private var count = 0
    private var total = Cost()
    private var most = Cost()

    @discardableResult
    mutating func measure<Value>(_ work: () async throws -> Value) async throws -> Value {
        let before = try StoreMeasurementTests.Usage.now()
        let started = ContinuousClock.now
        let value = try await work()
        let time = ContinuousClock.now - started
        let after = try StoreMeasurementTests.Usage.now()
        let processor = after.cpuSeconds - before.cpuSeconds
        let written = after.bytesWritten - before.bytesWritten
        count += 1
        total = Cost(
            time: total.time + time, processor: total.processor + processor, written: total.written + written
        )
        most = Cost(
            time: max(most.time, time), processor: max(most.processor, processor), written: max(most.written, written)
        )
        return value
    }

    var description: String {
        "\(count) of them, at the most \(Self.text(most)), together \(Self.text(total))"
    }

    private static func text(_ cost: Cost) -> String {
        "\(cost.time) (\(String(format: "%.3f", cost.processor)) s of CPU, \(cost.written) bytes)"
    }

    /// How busy the Mac is: its load over the last minute, for figures by the clock.
    static var load: String {
        var loads = [0.0, 0.0, 0.0]
        return getloadavg(&loads, 3) == 3 ? String(format: "%.0f", loads[0]) : "not known"
    }
}

/// The most memory this process held while some work ran.
final class MemoryPeak: Sendable {
    /// What it held before the work and at the most, in bytes.
    struct Reading: CustomStringConvertible {
        let before: UInt64
        let most: UInt64

        var description: String {
            "\(before) before and \(most) at most"
        }
    }

    private let highest = Mutex<UInt64>(0)

    /// Looks at it every few milliseconds during some work. What earlier work has freed is given back to the system
    /// first: until then it would count as held before, and hide what this work takes of it.
    static func during<Value>(_ work: () async throws -> Value) async throws -> (value: Value, memory: Reading) {
        malloc_zone_pressure_relief(nil, 0)
        let before = try footprint()
        let peak = MemoryPeak()
        let watch = Task.detached {
            while !Task.isCancelled {
                let now = try footprint()
                peak.highest.withLock { $0 = max($0, now) }
                try await Task.sleep(for: .milliseconds(5))
            }
        }
        defer { watch.cancel() }
        let value = try await work()
        return (value, Reading(before: before, most: peak.highest.withLock { $0 }))
    }

    /// This process's memory, as Activity Monitor counts it.
    private static func footprint() throws -> UInt64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        guard status == 0 else { throw StoreMeasurementTests.Failure.usageUnreadable }
        return info.ri_phys_footprint
    }
}
