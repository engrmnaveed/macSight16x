// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads how much power the processor, the Neural Engine and the memory use, from the energy counters macOS keeps for
/// them (docs/engineering/vitals/component-power.md).
///
/// The interface is not documented, so a macOS release can take it away, and a Mac whose counters have other names has
/// no figures here. Either way the source is unavailable, or covers fewer parts.
///
/// It is used only while watched (docs/decisions.md #42 D): it subscribes to the counters when someone first looks at
/// one of its figures, and drops the subscription soon after they stop. A read takes milliseconds of work inside macOS,
/// so every one runs off the shared pool (`OffPoolReader`).
public actor ComponentPowerSource: MetricSource {
    /// Every five seconds while watched, and not at all otherwise.
    static let rule = SamplingRule(whileWatched: .seconds(5), otherwise: nil)

    /// The shortest time a figure is made over: five seconds, less what a read can come early after a late one. The
    /// counters move every two seconds or so, all at once, so over a shorter time a figure would be nothing or twice
    /// what is true. The sampler's first two reads can be a second apart.
    static let shortest: Duration = .milliseconds(4500)

    /// How many times a request looks before it concludes that macOS does not give the counters.
    static let attempts = 3

    private static let log = SightLog(.vitals)

    /// What a request's looks found.
    private enum Look: Sendable {
        /// Counters that can be used.
        case found(EnergySubscription)
        /// None, and why not.
        case nothing(ReportFailure)
        /// It did not look: the request was cancelled, a call ahead of it is stuck, or the source let go meanwhile.
        case didNotLook
    }

    /// The source's identifier.
    public nonisolated let id = ComponentPowerMetric.source

    /// Nothing is asked of macOS before someone looks.
    public nonisolated let isUsedOnlyWhileWatched = true

    private let subscribe: ReportLibrary.Opener
    private let pause: Duration
    private let reads: OffPoolReader
    private var latest = LatestCapabilities()
    /// The way to the sampler for the run in progress, to say when a subscription is of no more use.
    private var requests: SourceRequests?
    /// What the reads read. Only a request makes one, so that nothing is asked of macOS once the source has let go.
    private var subscription: EnergySubscription?
    /// The report the next figures are made from, and how long before the last read it was made.
    private var baseline: (report: EnergyReport, age: Duration)?
    /// The parts a request in this run has found counters for. They stay covered for the rest of the run, as one odd
    /// look is no proof that they are gone (docs/decisions.md #30 d). Without counters their readings are unknown.
    private var found: Set<PowerComponent> = []
    /// How many times the source was connected or let go, so that nothing a call from before brings is kept.
    private var beginnings = 0

    /// Makes a source that reads this Mac's counters.
    public init() {
        self.init(
            subscribe: { group, isWanted throws(ReportFailure) in
                try ReportLibrary.subscribe(to: group, where: isWanted)
            },
            pause: .milliseconds(250)
        )
    }

    /// Makes a source that subscribes through `subscribe`, on `reads`, waiting `pause` between a request's looks.
    init(
        subscribe: @escaping ReportLibrary.Opener,
        pause: Duration = .zero,
        reads: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.component-power")
    ) {
        self.subscribe = subscribe
        self.pause = pause
        self.reads = reads
    }

    /// Begins a run, in which no request has found a counter yet.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        found = []
        drop()
        beginnings += 1
    }

    /// Drops the subscription. The next request makes another. One that a call still uses goes with that call.
    public func letGo() async {
        drop()
        beginnings += 1
    }

    /// Reports which parts have counters, subscribing to them to know. Unavailable when three looks find none, and no
    /// request in this run has found any before.
    ///
    /// While there is a subscription the last answer stands and macOS is not asked: the reads show when it is of no
    /// more use. The last answer is also repeated by a request that could not look. Before there is one, that request
    /// reports a source that covers nothing yet, whose reads fail until the sampler asks again.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        guard subscription == nil else { return repeatLast(as: ask) }
        switch await look() {
        case .didNotLook:
            return repeatLast(as: ask)
        case let .found(new):
            let components = found.union(new.components)
            let answer = SourceCapabilities(
                coverage: Dictionary(uniqueKeysWithValues: components.map { ($0.metric, .exact) }), rule: Self.rule
            )
            if latest.answer(ask, with: answer) {
                found = components
                subscription = new
                baseline = nil
            }
            return answer
        case let .nothing(failure):
            guard found.isEmpty else { return repeatLast(as: ask) }
            logMissing(failure)
            let answer = SourceCapabilities.unavailable(.interfaceMissing)
            latest.answer(ask, with: answer)
            return answer
        }
    }

    /// Reads the counters once, and gives the power each part used since a read at least five seconds before. The first
    /// reads after a subscription have none to compare with, and give every figure as unknown.
    ///
    /// Without a subscription a read fails, and asks macOS for nothing. It never says that the source is unavailable:
    /// said late, by a read from before the source let go, that would hold up the figures of someone who looks again
    /// (docs/engineering/vitals/README.md rule 18).
    public func sample(context: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let subscription else { throw .readFailed }
        let beginning = beginnings
        let report = try await reads.run { subscription.report() }
        guard beginning == beginnings else { throw .readFailed }
        let earlier = baseline
        baseline = report.map { ($0, .zero) }
        let components = report?.components ?? []
        if !components.isSuperset(of: subscription.components) {
            // A part has gone from the subscription. A new one shows whether it is still there.
            drop()
            requests?.capabilitiesChanged()
        }
        guard let report, !components.isEmpty else { throw .readFailed }
        guard let earlier, let elapsed = context.continuousElapsed else { return EnergyReport.unknown(found) }
        let age = earlier.age + elapsed
        guard age >= Self.shortest else {
            // Too soon for a figure. The next read compares with the same report, unless a counter began anew.
            if report.follows(earlier.report) {
                baseline = (earlier.report, age)
            }
            return EnergyReport.unknown(found)
        }
        return report.readings(of: found, since: earlier.report, seconds: age.timeInterval)
    }

    // MARK: - The subscription

    private func drop() {
        subscription = nil
        baseline = nil
    }

    /// Subscribes, up to `attempts` times, `pause` apart, until that gives a counter that can be used. The pause
    /// suspends; it holds no thread.
    private func look() async -> Look {
        let subscribe = subscribe
        let beginning = beginnings
        var failure = ReportFailure.noLibrary
        for attempt in 1 ... Self.attempts {
            if attempt > 1 {
                // A cancelled request does not wait. Its next look does not begin.
                try? await Task.sleep(for: pause)
            }
            guard beginning == beginnings,
                  let result = try? await reads.run({ Result { () throws(ReportFailure) in
                      try EnergySubscription(from: subscribe)
                  } }),
                  beginning == beginnings
            else { return .didNotLook }
            switch result {
            case let .success(new): return .found(new)
            case let .failure(reason): failure = reason
            }
        }
        return .nothing(failure)
    }

    // MARK: - Answers

    private func repeatLast(as ask: Int) -> SourceCapabilities {
        let last = latest.reported ?? SourceCapabilities(coverage: [:], rule: Self.rule)
        latest.answer(ask, with: last)
        return last
    }

    /// Says why there are no figures, once: not again for each request that finds the same.
    private func logMissing(_ failure: ReportFailure) {
        guard latest.reported != .unavailable(.interfaceMissing) else { return }
        switch failure {
        case .noLibrary: Self.log.notice("No component power: this macOS lacks the library, or a function of it")
        case .noChannels: Self.log.notice("No component power: no counter has a name the project knows")
        case .refused: Self.log.notice("No component power: macOS gave no report")
        case .noFigures: Self.log.notice("No component power: the counters gave nothing that can be used")
        }
    }
}
