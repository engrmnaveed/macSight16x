// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore

/// The battery and power source: charge, state, time remaining, health where published, the power supply, the
/// adapter's rating, Low Power Mode, and the charge of accessories in the system's power source list.
///
/// Reads the documented IOKit power sources interface only (docs/engineering/vitals/battery.md). A Mac without a
/// battery of its own reports `.unavailable(.hardwareAbsent)`.
public actor BatterySource: MetricSource {
    /// Every read waits on the power management daemon, so it runs on this queue rather than on the shared pool.
    private static let queue = DispatchQueue(label: "SightVitals.battery", qos: .utility)

    public nonisolated let id: MetricSourceID = BatteryMetric.source

    private let read: @Sendable () -> PowerSourcesSnapshot?
    /// The coverage last reported, so readings never claim more than the sampler was told.
    private var coverage: [MetricName: Coverage]?

    /// Makes a source that reads this Mac's power sources.
    public init() {
        self.init(read: PowerSourcesReader.read)
    }

    /// Makes a source that reads through `read`, which returns `nil` when the power sources could not be read.
    init(read: @escaping @Sendable () -> PowerSourcesSnapshot?) {
        self.read = read
    }

    /// Reports what this Mac's battery publishes. Unavailable when it has no battery, or when the system gives no power
    /// source information at all.
    public func capabilities() async -> SourceCapabilities {
        guard let snapshot = await readOffPool() else {
            coverage = nil
            return .unavailable(.interfaceMissing)
        }
        guard let battery = snapshot.battery else {
            coverage = nil
            return .unavailable(.hardwareAbsent)
        }
        let found = BatteryCoverage.coverage(of: battery)
        coverage = found
        return SourceCapabilities(coverage: found, rule: BatteryCoverage.rule)
    }

    /// Reads every battery metric once.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let snapshot = await readOffPool() else { throw .readFailed }
        guard let battery = snapshot.battery else { throw .unavailable(.hardwareAbsent) }
        let table = coverage ?? BatteryCoverage.coverage(of: battery)
        return BatteryReadings.readings(from: snapshot, coverage: table)
    }

    /// Reads whether this Mac has a battery and what its connected adapter reports about itself. Throws
    /// `SampleFailure.readFailed` when the power sources could not be read.
    public func facts() async throws(SampleFailure) -> BatteryFacts {
        guard let snapshot = await readOffPool() else { throw .readFailed }
        return BatteryFacts(snapshot)
    }

    private func readOffPool() async -> PowerSourcesSnapshot? {
        let read = read
        return await withCheckedContinuation { continuation in
            Self.queue.async {
                continuation.resume(returning: read())
            }
        }
    }
}
