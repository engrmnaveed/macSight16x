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
    /// Where a change of pressure asks for a read.
    private let pressureRequests: WatcherRequests
    /// The watcher this source follows pressure with, which lives as long as the source; `nil` in tests. Internal,
    /// and kept only so that a test can see the watcher goes with its source.
    let pressureWatcher: MemoryPressureWatcher?

    /// Makes a source that reads this Mac, and starts following memory pressure for as long as the source lives.
    public convenience init() {
        let reader = MemoryReader()
        let watcher = MemoryPressureWatcher()
        self.init(
            read: { () throws(MemoryReadFailure) in try reader.snapshot() },
            physicalMemory: { () throws(MemoryReadFailure) in try reader.constants().physicalMemory },
            pressure: { watcher.current },
            watcher: watcher
        )
    }

    /// Makes a source that takes its snapshots, physical memory and pressure level from elsewhere, for tests. A
    /// change of pressure asks for a read through `pressureRequests`.
    init(
        read: @escaping @Sendable () throws(MemoryReadFailure) -> MemorySnapshot,
        physicalMemory: @escaping @Sendable () throws(MemoryReadFailure) -> UInt64,
        pressure: @escaping @Sendable () -> Observed<MemoryPressure>,
        pressureRequests: WatcherRequests = WatcherRequests()
    ) {
        self.read = read
        self.physicalMemory = physicalMemory
        self.pressure = pressure
        self.pressureRequests = pressureRequests
        pressureWatcher = nil
    }

    private init(
        read: @escaping @Sendable () throws(MemoryReadFailure) -> MemorySnapshot,
        physicalMemory: @escaping @Sendable () throws(MemoryReadFailure) -> UInt64,
        pressure: @escaping @Sendable () -> Observed<MemoryPressure>,
        watcher: MemoryPressureWatcher
    ) {
        self.read = read
        self.physicalMemory = physicalMemory
        self.pressure = pressure
        pressureRequests = watcher.requests
        pressureWatcher = watcher
    }

    /// Lets a change of memory pressure ask the run that is starting for a read.
    public func connect(_ requests: SourceRequests) async {
        pressureRequests.connect(requests)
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

    /// The memory's facts, for the sampler to keep. They do not change while the Mac runs. A failed read leaves the
    /// sampler with what it had.
    public func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        guard case let .known(facts) = facts() else { throw .readFailed }
        return facts
    }

    /// The machine's physical memory, or unknown when the system did not give it.
    public func facts() -> Observed<MemoryFacts> {
        guard let bytes = try? physicalMemory(), let physicalMemory = Int64(exactly: bytes) else {
            return .unknown(.notReported)
        }
        return .known(MemoryFacts(physicalMemory: physicalMemory))
    }
}
