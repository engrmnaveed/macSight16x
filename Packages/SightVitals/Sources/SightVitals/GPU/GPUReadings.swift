// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Turns what the GPU's driver publishes into coverage and readings. Pure: no system call, no clock.
enum GPUReadings {
    /// The coverage of each metric for a GPU whose driver publishes these statistics: what it publishes, and no more.
    static func coverage(of statistics: GPUStatistics) -> [MetricName: Coverage] {
        var coverage: [MetricName: Coverage] = [:]
        if statistics.deviceUtilization != nil {
            coverage[GPUMetric.usage] = .exact
        }
        if statistics.memoryInUse != nil {
            coverage[GPUMetric.memoryUsed] = .exact
        }
        return coverage
    }

    /// The readings of one read, limited to the metrics in `coverage`. A metric it lists that this read did not give,
    /// or gave as a figure that cannot be right, is unknown. The keys are not documented, so such a figure means the
    /// key now says something else: it is dropped, not cut to fit.
    ///
    /// The memory in use cannot be more than `installedMemory`, in bytes, since the GPU shares the Mac's memory.
    static func readings(
        from statistics: GPUStatistics,
        coverage: [MetricName: Coverage],
        installedMemory: UInt64
    ) -> MetricReadings {
        var readings: MetricReadings = [:]
        func record(_ name: MetricName, _ value: Double?) {
            guard coverage[name, default: .unavailable] != .unavailable else { return }
            readings[MetricID(name)] = value.map { .known($0) } ?? .unknown(.notReported)
        }
        record(GPUMetric.usage, statistics.deviceUtilization.flatMap(share(percent:)))
        record(GPUMetric.memoryUsed, statistics.memoryInUse.flatMap { bytes in
            bytes >= 0 && UInt64(bytes) <= installedMemory ? Double(bytes) : nil
        })
        return readings
    }

    /// A percentage as a share, or `nil` outside 0 to 100.
    private static func share(percent: Int) -> Double? {
        (0 ... 100).contains(percent) ? Double(percent) / 100 : nil
    }
}
