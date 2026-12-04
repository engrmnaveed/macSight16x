// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The Mac's own battery: charge, state, time remaining, and the current, voltage, health and maximum capacity where
/// the battery publishes them.
///
/// Reads the documented IOKit power sources interface only (docs/engineering/vitals/battery.md). A Mac without a
/// battery of its own reports `.unavailable(.hardwareAbsent)`; where the power comes from is `PowerSource`'s.
public actor BatterySource: MetricSource {
    public nonisolated let id: MetricSourceID = BatteryMetric.source

    private let reads: PowerSourcesRead
    private var coverage = LatestCoverage()

    /// Makes a source that reads this Mac's power sources.
    public init() {
        self.init(reads: .live)
    }

    /// Makes a source that reads through `reads`.
    init(reads: PowerSourcesRead) {
        self.reads = reads
    }

    /// Reports what this Mac's battery publishes. Unavailable when it has no battery, or when the system gave no power
    /// source information at all in several attempts.
    public func capabilities() async -> SourceCapabilities {
        let ask = coverage.ask()
        guard let snapshot = await reads.untilAnswered() else {
            coverage.answer(ask, with: nil)
            return .unavailable(.interfaceMissing)
        }
        guard let battery = snapshot.battery else {
            coverage.answer(ask, with: nil)
            return .unavailable(.hardwareAbsent)
        }
        let found = BatteryCoverage.coverage(of: battery)
        coverage.answer(ask, with: found)
        return SourceCapabilities(coverage: found, rule: PowerSourcesRead.rule)
    }

    /// Reads every battery metric once.
    ///
    /// Once the source has reported a battery, a read that shows none is one failed read, not a missing battery: a
    /// single odd snapshot must not stop the source for the rest of the run.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let snapshot = await reads.once() else { throw .readFailed }
        guard let battery = snapshot.battery else {
            throw coverage.table == nil ? .unavailable(.hardwareAbsent) : .readFailed
        }
        let table = coverage.table ?? BatteryCoverage.coverage(of: battery)
        return BatteryReadings.readings(from: snapshot, coverage: table)
    }
}
