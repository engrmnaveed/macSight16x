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
    private var latest = LatestCapabilities()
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
    /// source information at all in several attempts. A request that could not look, because it was cancelled or
    /// because a read ahead of it is stuck, learns nothing, so it reports again what the source last reported,
    /// unavailable included; only when nothing was ever reported does it report the coverage every battery gives,
    /// and the next read decides.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        switch await reads.untilAnswered() {
        case .unanswered:
            return conclude(.interfaceMissing, ask: ask)
        case .interrupted:
            let last = latest.reported
                ?? SourceCapabilities(coverage: BatteryCoverage.promised, rule: PowerSourcesRead.rule)
            latest.answer(ask, with: last)
            return last
        case let .answered(snapshot):
            guard let battery = snapshot.battery else { return conclude(.hardwareAbsent, ask: ask) }
            let found = SourceCapabilities(coverage: BatteryCoverage.coverage(of: battery), rule: PowerSourcesRead.rule)
            if latest.answer(ask, with: found) {
                sawBattery()
            }
            return found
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
            // The source's own answer, numbered like a request, as the sampler numbers it.
            conclude(.hardwareAbsent, ask: latest.ask())
            throw .unavailable(.hardwareAbsent)
        }
        sawBattery()
        let table = latest.table ?? BatteryCoverage.coverage(of: battery)
        return BatteryReadings.readings(from: snapshot, coverage: table)
    }

    /// Keeps an answer that there is nothing to read, when it is the newest, and returns it.
    @discardableResult
    private func conclude(_ reason: SourceUnavailableReason, ask: Int) -> SourceCapabilities {
        let capabilities = SourceCapabilities.unavailable(reason)
        if latest.answer(ask, with: capabilities) {
            hasSeenBattery = false
            readsWithoutBattery = 0
        }
        return capabilities
    }

    private func sawBattery() {
        hasSeenBattery = true
        readsWithoutBattery = 0
    }
}
