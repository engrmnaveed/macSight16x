// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Where the Mac's power comes from, on any Mac: the supply it draws from, the connected adapter's rating, Low Power
/// Mode, and the charge of any UPS that identifies itself to macOS.
///
/// Reads the documented IOKit power sources interface only (docs/engineering/vitals/battery.md). Available wherever
/// that interface answers, with or without a battery.
public actor PowerSource: MetricSource {
    public nonisolated let id: MetricSourceID = PowerMetric.source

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

    /// Reports what this Mac can tell about its power. Unavailable only when the system gave no power source
    /// information at all in several attempts. A request cancelled before it could look reports the source available,
    /// with the coverage it last reported or the coverage every Mac gives, and the next read decides.
    public func capabilities() async -> SourceCapabilities {
        let ask = coverage.ask()
        switch await reads.untilAnswered() {
        case .unanswered:
            coverage.answer(ask, with: nil)
            return .unavailable(.interfaceMissing)
        case .cancelled:
            let table = coverage.table ?? PowerCoverage.promised
            coverage.answer(ask, with: table)
            return SourceCapabilities(coverage: table, rule: PowerSourcesRead.rule)
        case let .answered(snapshot):
            let found = PowerCoverage.coverage(of: snapshot)
            coverage.answer(ask, with: found)
            return SourceCapabilities(coverage: found, rule: PowerSourcesRead.rule)
        }
    }

    /// Reads every power metric once.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let snapshot = await reads.once() else { throw .readFailed }
        let table = coverage.table ?? PowerCoverage.coverage(of: snapshot)
        return PowerReadings.readings(from: snapshot, coverage: table)
    }

    /// Reads whether this Mac has a battery and what its connected adapter reports about itself. Throws
    /// `SampleFailure.readFailed` when the power sources could not be read.
    public func facts() async throws(SampleFailure) -> PowerFacts {
        guard let snapshot = await reads.once() else { throw .readFailed }
        return PowerFacts(snapshot)
    }
}
