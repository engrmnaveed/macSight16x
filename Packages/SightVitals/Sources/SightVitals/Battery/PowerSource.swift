// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Where the Mac's power comes from, on any Mac: the supply it draws from, the connected adapter's rating, Low Power
/// Mode, and the charge of any UPS that identifies itself to macOS. On a Mac with a battery, also the power it draws.
///
/// Reads the documented IOKit power sources interface, and for the power drawn one key of the battery's registry entry
/// (docs/engineering/vitals/battery.md). Available wherever the documented interface answers, with or without a
/// battery.
public actor PowerSource: MetricSource {
    public nonisolated let id: MetricSourceID = PowerMetric.source

    private let reads: PowerSourcesRead
    /// Passes the documented power source notifications on to the sampler, for as long as the source lives.
    private let watcher: PowerSourcesWatcher
    /// The facts the last read showed, to say when they change.
    private var factsSeen: PowerFacts?
    private var latest = LatestCapabilities()
    /// The way to the sampler for the run in progress, to say when an adapter has appeared on a Mac that had none.
    private var requests: SourceRequests?
    /// Whether a request in this run has looked at the power sources and found the source available. From then on, a
    /// request that finds no power source information in any attempt is, like one failed read, no proof that the
    /// interface is missing (docs/decisions.md #30 d): the last answer stands, and the sampler asks again at the
    /// minute. A request that could not look does not count, though it may report the source available.
    private var answeredAvailableThisRun = false

    /// Makes a source that reads this Mac's power sources, and asks for a read when the system says they changed.
    public init() {
        self.init(reads: .live, notifications: .system)
    }

    /// Makes a source that reads through `reads` and watches `notifications`, which by default registers nothing.
    init(reads: PowerSourcesRead, notifications: NotifyCenter = .silent) {
        self.reads = reads
        watcher = PowerSourcesWatcher(center: notifications, logsRefusals: notifications.isLogged)
    }

    /// Keeps the way to say that this Mac's coverage changed, and to ask for a read when the system says the power
    /// sources changed.
    /// The source starts watching the first time it is connected. A new run has had no answer yet.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        watcher.connect(requests)
        answeredAvailableThisRun = false
    }

    /// Reports what this Mac can tell about its power. Unavailable only when the system gave no power source
    /// information at all in several attempts, and only before a request in this run has looked and found the source
    /// available: after that, the last answer stands. A request that could not look, because it was cancelled or
    /// because a read ahead of it is stuck, learns nothing, so it reports again what the source last reported,
    /// unavailable included; only when nothing was ever reported does it report the coverage every Mac gives, and
    /// the next read decides.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        let outcome = await reads.untilAnswered()
        let found: SourceCapabilities = switch outcome {
        case .unanswered where answeredAvailableThisRun:
            latest.reported ?? .unavailable(.interfaceMissing)
        case .unanswered:
            .unavailable(.interfaceMissing)
        case .interrupted:
            latest.reported ?? SourceCapabilities(coverage: PowerCoverage.promised, rule: PowerSourcesRead.rule)
        case let .answered(snapshot):
            SourceCapabilities(coverage: PowerCoverage.coverage(of: snapshot), rule: PowerSourcesRead.rule)
        }
        latest.answer(ask, with: found)
        // Only a request that looked counts toward having had the source available this run.
        if case .answered = outcome {
            answeredAvailableThisRun = true
        }
        return found
    }

    /// Reads every power metric once. A metric the Mac did not give when the source reported its coverage is left
    /// out, and the source asks to be asked again, so the metric is covered from the next answer on.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let snapshot = await reads.once() else { throw .readFailed }
        let shown = PowerCoverage.coverage(of: snapshot)
        if latest.leavesOut(shown) {
            requests?.capabilitiesChanged()
        }
        // An adapter connected or disconnected, or a battery come or gone, changes the facts.
        let facts = PowerFacts(snapshot)
        if let seen = factsSeen, seen != facts {
            requests?.factsChanged()
        }
        factsSeen = facts
        return PowerReadings.readings(from: snapshot, coverage: latest.table ?? shown)
    }

    /// The power facts, for the sampler to keep, read through the shared reader off the shared pool.
    public func readFacts() async throws(SampleFailure) -> (any VitalsFacts)? {
        try await facts()
    }

    /// Reads whether this Mac has a battery and what its connected adapter reports about itself. Throws
    /// `SampleFailure.readFailed` when the power sources could not be read.
    public func facts() async throws(SampleFailure) -> PowerFacts {
        guard let snapshot = await reads.once() else { throw .readFailed }
        return PowerFacts(snapshot)
    }

    public func discardAnswer() async {
        latest.forget()
        answeredAvailableThisRun = false
    }
}
