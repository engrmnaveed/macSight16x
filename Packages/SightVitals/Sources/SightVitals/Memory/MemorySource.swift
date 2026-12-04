// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads this Mac's memory: how much is used and by what, swap, and pressure (VIT-2).
///
/// The metrics are in `MemoryMetric`; how each is worked out, and what it was checked against, is in
/// docs/engineering/vitals/memory.md. A read takes microseconds and blocks nothing, so it runs where it is called.
public final class MemorySource: MetricSource {
    /// Every metric is reported by the system, so each is exact. Pressure is still unknown in a reading until the
    /// level first changes.
    static let coverage: [MetricName: Coverage] = Dictionary(
        uniqueKeysWithValues: MemoryMetric.all.map { ($0, Coverage.exact) }
    )

    private static let log = SightLog(.vitals)

    /// The source's identifier, `memory`.
    public let id: MetricSourceID = "memory"

    private let read: @Sendable () throws(MemoryReadFailure) -> MemorySnapshot
    private let physicalMemory: @Sendable () throws(MemoryReadFailure) -> UInt64
    private let pressure: @Sendable () -> Observed<MemoryPressure>

    /// Makes a source that reads this Mac, and starts following memory pressure for as long as the source lives.
    public convenience init() {
        let reader = MemoryReader()
        let watcher = MemoryPressureWatcher()
        self.init(
            read: { () throws(MemoryReadFailure) in try reader.snapshot() },
            physicalMemory: { () throws(MemoryReadFailure) in try reader.constants().physicalMemory },
            pressure: { watcher.current }
        )
    }

    /// Makes a source that takes its snapshots, physical memory and pressure level from elsewhere, for tests.
    init(
        read: @escaping @Sendable () throws(MemoryReadFailure) -> MemorySnapshot,
        physicalMemory: @escaping @Sendable () throws(MemoryReadFailure) -> UInt64,
        pressure: @escaping @Sendable () -> Observed<MemoryPressure>
    ) {
        self.read = read
        self.physicalMemory = physicalMemory
        self.pressure = pressure
    }

    /// Covers every metric in `MemoryMetric`, or nothing when this Mac's kernel does not give the page counts the
    /// source reads. A read that fails for another reason leaves the source available: `sample` reports the failure.
    public func capabilities() async -> SourceCapabilities {
        do {
            _ = try read()
        } catch where error.isInterfaceMissing {
            Self.log.notice("Memory source unavailable: \(error.call, privacy: .public) gave too few fields")
            return .unavailable(.interfaceMissing)
        } catch {
            Self.log.notice("Memory read failed: \(error.call, privacy: .public) gave \(error.code, privacy: .public)")
        }
        return SourceCapabilities(coverage: Self.coverage)
    }

    /// Reads every metric once.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let snapshot: MemorySnapshot
        do {
            snapshot = try read()
        } catch where error.isInterfaceMissing {
            Self.log.notice("Memory source unavailable: \(error.call, privacy: .public) gave too few fields")
            throw .unavailable(.interfaceMissing)
        } catch {
            Self.log.debug("Memory read failed: \(error.call, privacy: .public) gave \(error.code, privacy: .public)")
            throw .readFailed
        }
        return MemoryFormulas.readings(from: snapshot, pressure: pressure())
    }

    /// The machine's physical memory, or unknown when the system did not give it.
    public func facts() -> Observed<MemoryFacts> {
        guard let bytes = try? physicalMemory(), let physicalMemory = Int64(exactly: bytes) else {
            return .unknown(.notReported)
        }
        return .known(MemoryFacts(physicalMemory: physicalMemory))
    }
}
