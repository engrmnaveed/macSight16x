// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads how much power the processor, the Neural Engine and the memory use, from the energy counters macOS keeps for
/// them (docs/engineering/vitals/component-power.md).
///
/// The interface is not documented, so a macOS release can take it away, and a Mac whose counters have other names has
/// no figures here. Either way the source is unavailable, or covers fewer parts.
///
/// A Mac can also have a counter that stands still: a processor's that never moves says nothing of its power. So a part
/// that always uses some is covered only once its counter has been seen to move, which the first look waits for.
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

    /// How many times a look reads its subscription again, a pause before each, for a counter that has not moved yet:
    /// four and a half seconds with the pauses of the app. The counters move every two seconds or so.
    static let glances = 18

    /// How many reads the source makes, at the least, between two times it asks to be asked again: a minute's.
    static let readsBetweenRequests = 12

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
    private let pause: @Sendable () async -> Void
    private let reads: OffPoolReader
    private var latest = LatestCapabilities()
    /// The way to the sampler for the run in progress, to say when a subscription is of no more use.
    private var requests: SourceRequests?
    /// What the reads read. Only a request makes one, so that nothing is asked of macOS once the source has let go.
    private var subscription: EnergySubscription?
    /// The report the next figures are made from, and how long before the last read it was made.
    private var baseline: (report: EnergyReport, age: Duration)?
    /// The parts a request in this run has found counters for, each with the most it had in one report. They stay
    /// covered for the rest of the run, as one odd look is no proof that they are gone (docs/decisions.md #30 d). A
    /// part with fewer counters than that is not whole, and unknown until it has as many again: the figure would be too
    /// small, and neither a reading nor the row that shows one can say "at least".
    private var whole: [PowerComponent: Int] = [:]
    /// The parts of which a counter has moved in this run. One that cannot be off is covered only once it is here.
    private var moving: Set<PowerComponent> = []
    /// How many reads were made since the source last asked to be asked.
    private var readsSinceRequest = readsBetweenRequests
    /// How many times the source was connected or let go, so that nothing a call from before brings is kept.
    private var beginnings = 0

    /// Makes a source that reads this Mac's counters.
    public init() {
        self.init(
            subscribe: { group, isWanted throws(ReportFailure) in
                try ReportLibrary.subscribe(to: group, where: isWanted)
            },
            // A cancelled request does not wait. Its next look does not begin.
            pause: { try? await Task.sleep(for: .milliseconds(250)) }
        )
    }

    /// Makes a source that subscribes through `subscribe`, on `reads`, waiting for `pause` between a request's looks.
    init(
        subscribe: @escaping ReportLibrary.Opener,
        pause: @escaping @Sendable () async -> Void = {},
        reads: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.component-power")
    ) {
        self.subscribe = subscribe
        self.pause = pause
        self.reads = reads
    }

    /// Begins a run, in which no request has found a counter yet.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        beginnings += 1
        await discardAnswer()
    }

    public func discardAnswer() async {
        latest.forget()
        whole = [:]
        moving = []
        readsSinceRequest = Self.readsBetweenRequests
        drop()
    }

    /// Drops the subscription. The next request makes another. One that a call still uses goes with that call.
    public func letGo() async {
        drop()
        beginnings += 1
    }

    /// Reports which parts have counters that count, subscribing to them to know. Unavailable when three looks find
    /// none, or one finds only counters that stand still, and no request in this run has found any before.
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
            let most = whole.merging(counting(in: new.channels), uniquingKeysWith: max)
            guard !most.isEmpty else { return noFigures(because: .standingStill, as: ask) }
            let answer = SourceCapabilities(
                coverage: Dictionary(uniqueKeysWithValues: most.keys.map { ($0.metric, .exact) }), rule: Self.rule
            )
            if latest.answer(ask, with: answer) {
                whole = most
                subscription = new
                baseline = nil
            }
            return answer
        case let .nothing(failure):
            return noFigures(because: failure, as: ask)
        }
    }

    /// Reads the counters once, and gives the power each part used since a read at least five seconds before. The first
    /// reads after a subscription have none to compare with, and give every figure as unknown.
    ///
    /// Without a subscription a read fails, and asks macOS for nothing. It never says that the source is unavailable:
    /// only a new subscription shows whether the counters are gone, and `capabilities()` makes one.
    public func sample(context: SampleContext) async throws(SampleFailure) -> MetricReadings {
        guard let subscription else { throw .readFailed }
        let beginning = beginnings
        let report = try await reads.run { subscription.report() }
        guard beginning == beginnings else { throw .readFailed }
        let earlier = baseline
        baseline = report.map { ($0, .zero) }
        if let report, let earlier {
            moving.formUnion(report.moved(since: earlier.report))
        }
        let channels = counting(in: report?.channels ?? [:])
        askAgainIfDue(after: channels)
        guard let report, !channels.isEmpty else { throw .readFailed }
        guard let earlier, let elapsed = context.continuousElapsed else { return EnergyReport.unknown(whole.keys) }
        let age = earlier.age + elapsed
        guard age >= Self.shortest else {
            // Too soon for a figure. The next read compares with the same report, unless a counter began anew.
            if report.follows(earlier.report) {
                baseline = (earlier.report, age)
            }
            return EnergyReport.unknown(whole.keys)
        }
        return report.readings(of: whole, since: earlier.report, seconds: age.timeInterval)
    }

    /// Drops the subscription and asks to be asked again when a report has other counters than the source counts on:
    /// a part, or one counter of a part, has gone, or one that could not be used now can. Only a new subscription
    /// shows what macOS has. That is done at once, and then about once a minute while it goes on, so that a counter
    /// that comes back is found while someone still looks. In between, the parts that are whole are read on the
    /// subscription there is.
    ///
    /// One that gives nothing at all is dropped at once, whenever that is. Its reads fail, and so the sampler asks
    /// again within a minute by itself.
    private func askAgainIfDue(after channels: [PowerComponent: Int]) {
        readsSinceRequest += 1
        guard channels != whole else { return }
        // The report a look makes can lack a counter that the later ones have, so the reads count too. Only a look
        // adds a part, since it says what the source covers.
        whole.merge(channels.filter { whole[$0.key] != nil }, uniquingKeysWith: max)
        let isDue = readsSinceRequest >= Self.readsBetweenRequests
        if isDue || channels.isEmpty {
            drop()
        }
        if isDue {
            requests?.capabilitiesChanged()
            readsSinceRequest = 0
        }
    }

    // MARK: - The subscription

    private func drop() {
        subscription = nil
        baseline = nil
    }

    /// Whether a part is one to give figures of: it can be off, or its counters have been seen to move in this run.
    private func isCounting(_ component: PowerComponent) -> Bool {
        component.canBeOff || moving.contains(component)
    }

    /// The parts of these that are counting.
    private func counting(in channels: [PowerComponent: Int]) -> [PowerComponent: Int] {
        channels.filter { isCounting($0.key) }
    }

    /// Subscribes, up to `attempts` times, with a pause between two, until that gives a counter that can be used, and
    /// sees which of them count. The pause suspends; it holds no thread.
    private func look() async -> Look {
        let subscribe = subscribe
        let beginning = beginnings
        var failure = ReportFailure.noLibrary
        for attempt in 1 ... Self.attempts {
            if attempt > 1 {
                await pause()
            }
            guard beginning == beginnings,
                  let result = try? await reads.run({ Result { () throws(ReportFailure) in
                      try EnergySubscription(from: subscribe)
                  } }),
                  beginning == beginnings
            else { return .didNotLook }
            switch result {
            case let .success(new): return await seesWhatCounts(in: new, since: beginning) ? .found(new) : .didNotLook
            case let .failure(reason): failure = reason
            }
        }
        return .nothing(failure)
    }

    /// Reads a new subscription, a pause before each time, until every part in it is known to count, `glances` times at
    /// the most. A part seen to count in this run is not waited for again. Returns whether it could look all that time.
    private func seesWhatCounts(in new: EnergySubscription, since beginning: Int) async -> Bool {
        for _ in 0 ..< Self.glances {
            guard !new.channels.keys.allSatisfy(isCounting) else { return true }
            await pause()
            guard beginning == beginnings else { return false }
            let report: EnergyReport?
            do {
                report = try await reads.run { new.report() }
            } catch {
                return false
            }
            guard beginning == beginnings else { return false }
            if let report {
                moving.formUnion(report.moved(since: new.first))
            }
        }
        return true
    }

    // MARK: - Answers

    private func repeatLast(as ask: Int) -> SourceCapabilities {
        let last = latest.reported ?? SourceCapabilities(coverage: [:], rule: Self.rule)
        latest.answer(ask, with: last)
        return last
    }

    /// The answer of a look that found nothing to read: the last one again once a request in this run has found
    /// something, and otherwise that the interface is missing.
    private func noFigures(because failure: ReportFailure, as ask: Int) -> SourceCapabilities {
        guard whole.isEmpty else { return repeatLast(as: ask) }
        logMissing(failure)
        let answer = SourceCapabilities.unavailable(.interfaceMissing)
        latest.answer(ask, with: answer)
        return answer
    }

    /// Says why there are no figures, once: not again for each request that finds the same.
    private func logMissing(_ failure: ReportFailure) {
        guard latest.reported != .unavailable(.interfaceMissing) else { return }
        switch failure {
        case .noLibrary: Self.log.notice("No component power: this macOS lacks the library, or a function of it")
        case .noChannels: Self.log.notice("No component power: no counter has a name the project knows")
        case .refused: Self.log.notice("No component power: macOS gave no report")
        case .noFigures: Self.log.notice("No component power: the counters gave nothing that can be used")
        case .standingStill: Self.log.notice("No component power: the counters stand still")
        }
    }
}
