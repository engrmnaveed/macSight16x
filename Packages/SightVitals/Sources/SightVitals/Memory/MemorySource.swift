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
    private let pressure: @Sendable () -> Observed<MemoryPressure>

    /// Makes a source that reads this Mac, and starts following memory pressure for as long as the source lives.
    public convenience init() {
        let watcher = MemoryPressureWatcher()
        self.init(read: MemoryReader.snapshot, pressure: { watcher.current })
    }

    /// Makes a source that takes its snapshots and pressure level from elsewhere, for tests.
    init(
        read: @escaping @Sendable () throws(MemoryReadFailure) -> MemorySnapshot,
        pressure: @escaping @Sendable () -> Observed<MemoryPressure>
    ) {
        self.read = read
        self.pressure = pressure
    }

    /// Covers every metric in `MemoryMetric`, or nothing when this Mac's memory figures cannot be read.
    public func capabilities() async -> SourceCapabilities {
        do {
            _ = try read()
        } catch {
            Self.log.notice(
                "Memory source unavailable: \(error.call, privacy: .public) returned \(error.code, privacy: .public)"
            )
            return .unavailable(.interfaceMissing)
        }
        return SourceCapabilities(coverage: Self.coverage)
    }

    /// Reads every metric once.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let snapshot: MemorySnapshot
        do {
            snapshot = try read()
        } catch {
            Self.log.debug("Memory read failed: \(error.call, privacy: .public) gave \(error.code, privacy: .public)")
            throw .readFailed
        }
        return MemoryFormulas.readings(from: snapshot, pressure: pressure())
    }

    /// The machine's physical memory, read now, or unknown when the system did not give it.
    public func facts() -> Observed<MemoryFacts> {
        guard let bytes = try? MemoryReader.physicalMemory(), let physicalMemory = Int64(exactly: bytes) else {
            return .unknown(.notReported)
        }
        return .known(MemoryFacts(physicalMemory: physicalMemory))
    }
}
