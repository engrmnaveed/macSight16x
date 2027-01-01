// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads CPU usage for the whole machine, each core and each kind of core, and the load averages.
///
/// Usage is a share of the time since the previous read, so the first read, and any read after something came
/// between, gives none. What each metric means is in `CPUMetric`, and where it comes from in
/// docs/engineering/vitals/cpu.md. Facts that do not change from second to second are on `facts()`.
public actor CPUSource: MetricSource {
    /// The source's identifier.
    public nonisolated let id: MetricSourceID = "cpu"

    private let levelCount: Int?
    private let read: @Sendable () -> CPUSnapshot?
    private var previous: CPUSnapshot?

    /// Makes the source for this Mac.
    public init() {
        let levelCount: Int? = if case let .known(count) = CPUReader.levelCount() {
            count
        } else {
            nil
        }
        self.init(levelCount: levelCount, read: { CPUReader.snapshot() })
    }

    /// Makes a source that reads snapshots from `read`, on a Mac with `levelCount` kinds of core.
    init(levelCount: Int?, read: @escaping @Sendable () -> CPUSnapshot?) {
        self.levelCount = levelCount
        self.read = read
    }

    /// Every metric this source names, and whether it gives the levels on this Mac.
    ///
    /// The source is always available: `host_processor_info` is on every macOS. It does not read here, so one
    /// failure cannot hide the source; a read that fails is a failed read, and the next slot tries again.
    public func capabilities() -> SourceCapabilities {
        Self.capabilities(givesLevels: CoreLayout.isDocumented(levelCount: levelCount))
    }

    /// Reads the counters and returns the shares of time since the previous read, and the load averages.
    public func sample(context: SampleContext) throws(SampleFailure) -> MetricReadings {
        guard let current = read(), !current.cores.isEmpty else {
            throw .readFailed
        }
        defer { previous = current }
        let layout = CoreLayout.documented(levelCount: levelCount, coreCount: current.cores.count)
        return CPUUsage.readings(previous: previous, current: current, context: context, layout: layout)
    }

    /// Reads the facts about this Mac's processor now: core counts, kinds of core, and when the Mac started.
    public nonisolated func facts() -> CPUFacts {
        CPUReader.facts()
    }

    /// The processor's facts, for the sampler to keep. They do not change while the Mac runs.
    public nonisolated func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        facts()
    }

    /// The coverage of a source that can read: every name exact, the level names only where it gives levels.
    static func capabilities(givesLevels: Bool) -> SourceCapabilities {
        var names = CPUUsage.Names.machine.all + CPUUsage.Names.core.all + CPUUsage.loadNames
        if givesLevels {
            names += CPUUsage.Names.level.all
        }
        return SourceCapabilities(coverage: Dictionary(uniqueKeysWithValues: names.map { ($0, .exact) }))
    }

    public func discardAnswer() async {
        previous = nil
    }
}
