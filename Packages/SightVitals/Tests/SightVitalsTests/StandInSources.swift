// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightVitals

// Sources that stand in for real ones. None of them reads anything from the system.

enum StandIn {
    static let value = MetricName(rawValue: "standin.value")
    static let other = MetricName(rawValue: "standin.other")
    static let metric = MetricID(value)

    static func coverage(_ rule: SamplingRule = .standard) -> SourceCapabilities {
        SourceCapabilities(coverage: [value: .exact], rule: rule)
    }
}

/// Answers at once with the number of times it has been read.
actor CountingSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let rule: SamplingRule
    private(set) var reads = 0

    init(_ id: String, rule: SamplingRule = .standard) {
        self.id = MetricSourceID(rawValue: id)
        self.rule = rule
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage(rule)
    }

    func sample() -> MetricReadings {
        reads += 1
        return [StandIn.metric: .known(Double(reads))]
    }
}

/// Takes a set time on the test's clock to answer each read.
actor SlowSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let clock: ManualClock
    private let takes: Duration
    private(set) var reads = 0

    init(_ id: String, clock: ManualClock, takes: Duration) {
        self.id = MetricSourceID(rawValue: id)
        self.clock = clock
        self.takes = takes
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage()
    }

    func sample() async -> MetricReadings {
        reads += 1
        let read = reads
        try? await clock.sleep(until: clock.now.advanced(by: takes), tolerance: nil)
        return [StandIn.metric: .known(Double(read))]
    }
}

/// Fails or succeeds as its script says, one entry per read, then succeeds.
actor ScriptedSource: MetricSource {
    nonisolated let id: MetricSourceID
    private var script: [SampleFailure?]
    private(set) var reads = 0

    init(_ id: String, script: [SampleFailure?]) {
        self.id = MetricSourceID(rawValue: id)
        self.script = script
    }

    func capabilities() -> SourceCapabilities {
        StandIn.coverage()
    }

    func sample() throws(SampleFailure) -> MetricReadings {
        reads += 1
        if !script.isEmpty, let failure = script.removeFirst() {
            throw failure
        }
        return [StandIn.metric: .known(Double(reads))]
    }
}

/// Reports itself unavailable, and counts the reads it should never get.
actor UnavailableSource: MetricSource {
    nonisolated let id: MetricSourceID
    private let reason: SourceUnavailableReason
    private(set) var reads = 0

    init(_ id: String, reason: SourceUnavailableReason) {
        self.id = MetricSourceID(rawValue: id)
        self.reason = reason
    }

    func capabilities() -> SourceCapabilities {
        .unavailable(reason)
    }

    func sample() throws(SampleFailure) -> MetricReadings {
        reads += 1
        throw .unavailable(reason)
    }
}

/// Returns the same readings every time and keeps no state: a source that does nothing.
struct QuietSource: MetricSource {
    let id: MetricSourceID
    let name: MetricName
    private let readings: MetricReadings

    /// A source with this many metrics, each an instance of one name of its own.
    init(_ id: String, metrics: Int) {
        self.id = MetricSourceID(rawValue: id)
        let name = MetricName(rawValue: "\(id).value")
        self.name = name
        readings = Dictionary(uniqueKeysWithValues: (0 ..< metrics).map { index in
            (MetricID(name, instance: .index(index)), Observed<Double>.known(Double(index)))
        })
    }

    func capabilities() -> SourceCapabilities {
        SourceCapabilities(coverage: [name: .exact])
    }

    func sample() -> MetricReadings {
        readings
    }
}
