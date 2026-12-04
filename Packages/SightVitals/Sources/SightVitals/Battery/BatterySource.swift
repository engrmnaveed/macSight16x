// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The Mac's own battery: charge, state, time remaining, and the current, voltage, health and maximum capacity where
/// the battery publishes them.
///
/// Reads the documented IOKit power sources interface only (docs/engineering/vitals/battery.md). A Mac without a
/// battery of its own reports `.unavailable(.hardwareAbsent)`; where the power comes from is `PowerSource`'s.
public actor BatterySource: MetricSource {
    /// How many reads in a row may show no battery, after one was seen, before the battery is taken to be gone: a
    /// minute at the rate while watched, twelve minutes otherwise. A passing glitch should last seconds: the IOKit
    /// header says finding a built-in battery at boot may take many seconds. A battery that is really gone is rare, and
    /// until it is called gone each read is only a gap (docs/engineering/vitals/battery.md §1).
    static let readsWithoutBatteryBeforeGone = 12

    public nonisolated let id: MetricSourceID = BatteryMetric.source

    private let reads: PowerSourcesRead
    private var coverage = LatestCoverage()
    /// Whether a read has shown a battery since the source was last told there is none.
    private var hasSeenBattery = false
    /// Reads in a row that showed no battery since one was seen.
    private var readsWithoutBattery = 0

    /// Makes a source that reads this Mac's power sources.
    public init() {
        self.init(reads: .live)
    }

    /// Makes a source that reads through `reads`.
    init(reads: PowerSourcesRead) {
        self.reads = reads
    }

    /// Reports what this Mac's battery publishes. Unavailable when it has no battery, or when the system gave no power
    /// source information at all in several attempts. A request cancelled before it could look reports the source
    /// available, with the coverage it last reported or the coverage every battery gives, and the next read decides.
    public func capabilities() async -> SourceCapabilities {
        let ask = coverage.ask()
        switch await reads.untilAnswered() {
        case .unanswered:
            return unavailable(ask, because: .interfaceMissing)
        case .cancelled:
            let table = coverage.table ?? BatteryCoverage.promised
            coverage.answer(ask, with: table)
            return SourceCapabilities(coverage: table, rule: PowerSourcesRead.rule)
        case let .answered(snapshot):
            guard let battery = snapshot.battery else { return unavailable(ask, because: .hardwareAbsent) }
            let found = BatteryCoverage.coverage(of: battery)
            if coverage.answer(ask, with: found) {
                sawBattery()
            }
            return SourceCapabilities(coverage: found, rule: PowerSourcesRead.rule)
        }
    }

    /// Reads every battery metric once.
    ///
    /// Once a read has shown a battery, a read that shows none is one failed read, not a missing battery, so a single
    /// odd snapshot does not stop the source for the run. After `readsWithoutBatteryBeforeGone` such reads in a row,
    /// the battery is taken to be gone.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let snapshot = await reads.once() else { throw .readFailed }
        guard let battery = snapshot.battery else {
            guard hasSeenBattery else { throw .unavailable(.hardwareAbsent) }
            readsWithoutBattery += 1
            guard readsWithoutBattery >= Self.readsWithoutBatteryBeforeGone else { throw .readFailed }
            hasSeenBattery = false
            readsWithoutBattery = 0
            throw .unavailable(.hardwareAbsent)
        }
        sawBattery()
        let table = coverage.table ?? BatteryCoverage.coverage(of: battery)
        return BatteryReadings.readings(from: snapshot, coverage: table)
    }

    /// Keeps a request's answer that there is nothing to read, when it is the newest, and reports it.
    private func unavailable(_ ask: Int, because reason: SourceUnavailableReason) -> SourceCapabilities {
        if coverage.answer(ask, with: nil) {
            hasSeenBattery = false
            readsWithoutBattery = 0
        }
        return .unavailable(reason)
    }

    private func sawBattery() {
        hasSeenBattery = true
        readsWithoutBattery = 0
    }
}
