// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The Mac's own battery: charge, state, time remaining, and the current, voltage, health, maximum capacity and charge
/// cycles where the battery publishes them.
///
/// Reads the documented IOKit power sources interface, and the battery's registry entry for the cycles and for what
/// that interface leaves out (docs/engineering/vitals/battery.md). A Mac without a battery of its own reports
/// `.unavailable(.hardwareAbsent)`; where the power comes from is `PowerSource`'s.
public actor BatterySource: MetricSource {
    /// How many reads in a row may show no battery, after one was seen, before the battery is taken to be gone: a
    /// minute at the rate while watched, twelve minutes otherwise. A passing glitch should last seconds: the IOKit
    /// header says finding a built-in battery at boot may take many seconds. A battery that is really gone is rare, and
    /// until it is called gone each read is only a gap (docs/engineering/vitals/battery.md §1).
    static let readsWithoutBatteryBeforeGone = 12

    /// The least sampling time from the first of those reads to the one that calls the battery gone: what the
    /// limit's reads take at the watched rate (the intervals between them), less a second, so that wakeups a little
    /// late cannot hold the last one back. Reads asked for by notifications, which can come once a second, then
    /// cannot call the battery gone in much less than a minute. Unwatched, the reads alone take longer.
    static var goneFloor: Duration {
        PowerSourcesRead.rule.whileWatched * (readsWithoutBatteryBeforeGone - 1) - .seconds(1)
    }

    public nonisolated let id: MetricSourceID = BatteryMetric.source

    private let reads: PowerSourcesRead
    /// Passes the documented power source notifications on to the sampler, for as long as the source lives.
    private let watcher: PowerSourcesWatcher
    private var latest = LatestCapabilities()
    /// Whether a read has shown a battery since the source was last told there is none.
    private var hasSeenBattery = false
    /// Reads in a row that showed no battery since one was seen.
    private var readsWithoutBattery = 0
    /// The sampling time, since the last successful read, at which the first of those reads came, or `nil` when it
    /// is not known.
    private var firstWithoutBattery: Duration?
    /// The way to the sampler for the run in progress, to say when the battery publishes a key it did not before.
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

    /// Keeps the way to say that the battery's coverage changed, and to ask for a read when the system says the power
    /// sources changed.
    /// The source starts watching the first time it is connected. A new run has had no answer yet.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        watcher.connect(requests)
        answeredAvailableThisRun = false
    }

    /// Reports what this Mac's battery publishes. Unavailable when it has no battery, or when the system gave no power
    /// source information at all in several attempts before a request in this run has looked and found the source
    /// available: after that, the last answer stands. A request that could not look, because it was cancelled or
    /// because a read ahead of it is stuck, learns nothing, so it reports again what the source last reported,
    /// unavailable included; only when nothing was ever reported does it report the coverage every battery gives,
    /// and the next read decides. Once a battery was seen, a request that shows none decides nothing either, as one
    /// such read decides nothing: the sampler asks a failing source again every minute, and one odd snapshot at that
    /// moment must not end what the reads would still call a passing glitch.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        switch await reads.untilAnswered() {
        case .unanswered:
            guard answeredAvailableThisRun, let last = latest.reported else {
                return conclude(.interfaceMissing, ask: ask)
            }
            latest.answer(ask, with: last)
            return last
        case .interrupted:
            let last = latest.reported
                ?? SourceCapabilities(coverage: BatteryCoverage.promised, rule: PowerSourcesRead.rule)
            latest.answer(ask, with: last)
            return last
        case let .answered(snapshot):
            let answer = answer(to: snapshot, ask: ask)
            // Only a request that looked counts toward having had the source available this run.
            if answer.isAvailable {
                answeredAvailableThisRun = true
            }
            return answer
        }
    }

    /// What a request that looked reports, from the snapshot it saw.
    private func answer(to snapshot: PowerSourcesSnapshot, ask: Int) -> SourceCapabilities {
        guard let battery = snapshot.battery else {
            guard hasSeenBattery, let last = latest.reported else { return conclude(.hardwareAbsent, ask: ask) }
            latest.answer(ask, with: last)
            return last
        }
        let found = SourceCapabilities(
            coverage: BatteryCoverage.coverage(of: battery, registry: snapshot.batteryRegistry),
            rule: PowerSourcesRead.rule
        )
        if latest.answer(ask, with: found) {
            sawBattery()
        }
        return found
    }

    /// Reads every battery metric once.
    ///
    /// Once a read has shown a battery, a read that shows none is one failed read, not a missing battery, so a single
    /// odd snapshot does not stop the source for the run. After `readsWithoutBatteryBeforeGone` such reads in a row,
    /// and no sooner than `goneFloor` of sampling after the first of them when that time is known, the battery is
    /// taken to be gone. A key the battery did not publish when the source reported its coverage is
    /// left out, and the source asks to be asked again, so the key is covered from the next answer on.
    public func sample(context: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let snapshot = await reads.once() else { throw .readFailed }
        guard let battery = snapshot.battery else {
            guard hasSeenBattery else { throw .unavailable(.hardwareAbsent) }
            readsWithoutBattery += 1
            if readsWithoutBattery == 1 {
                firstWithoutBattery = context.sincePrevious
            }
            guard readsWithoutBattery >= Self.readsWithoutBatteryBeforeGone else { throw .readFailed }
            // Not before the floor after the first of them, when both times are known; otherwise the count decides.
            if let first = firstWithoutBattery, let since = context.sincePrevious, since - first < Self.goneFloor {
                throw .readFailed
            }
            // The source's own answer, numbered like a request, as the sampler numbers it.
            conclude(.hardwareAbsent, ask: latest.ask())
            throw .unavailable(.hardwareAbsent)
        }
        sawBattery()
        let shown = BatteryCoverage.coverage(of: battery, registry: snapshot.batteryRegistry)
        if latest.leavesOut(shown) {
            requests?.capabilitiesChanged()
        }
        return BatteryReadings.readings(from: snapshot, coverage: latest.table ?? shown)
    }

    /// Keeps an answer that there is nothing to read, when it is the newest, and returns it.
    @discardableResult
    private func conclude(_ reason: SourceUnavailableReason, ask: Int) -> SourceCapabilities {
        let capabilities = SourceCapabilities.unavailable(reason)
        if latest.answer(ask, with: capabilities) {
            hasSeenBattery = false
            readsWithoutBattery = 0
            firstWithoutBattery = nil
        }
        return capabilities
    }

    private func sawBattery() {
        hasSeenBattery = true
        readsWithoutBattery = 0
        firstWithoutBattery = nil
    }

    public func discardAnswer() async {
        latest.forget()
        answeredAvailableThisRun = false
        hasSeenBattery = false
        readsWithoutBattery = 0
        firstWithoutBattery = nil
    }
}
