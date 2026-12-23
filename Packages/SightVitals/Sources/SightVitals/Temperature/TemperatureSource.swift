// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads the temperatures of the battery, of the SSD, and of the sensors macOS numbers without saying where they sit
/// (docs/engineering/vitals/temperature.md).
///
/// The interface is not documented, so a macOS release can take it away, and a Mac whose sensors have other names has
/// no temperatures here until its names are recorded. Either way the source is unavailable, or covers fewer parts.
///
/// It is used only while watched: it first asks the system for anything when someone first looks at a temperature, and
/// lets go of the system's client soon after they stop. A read waits on the hardware for tens of milliseconds, so every
/// one runs off the shared pool (`OffPoolReader`).
public actor TemperatureSource: MetricSource {
    /// Every two seconds while watched, and not at all otherwise.
    static let rule = SamplingRule(whileWatched: .seconds(2), otherwise: nil)

    /// How many times a request looks before it concludes what this Mac's sensors give.
    static let attempts = 3

    /// How many reads come between two requests to be asked again: about a minute's worth.
    static let readsBetweenRequests = 30

    /// The source's identifier.
    public nonisolated let id = TemperatureMetric.source

    /// Nothing is asked of the sensors before someone looks.
    public nonisolated let isUsedOnlyWhileWatched = true

    private let find: HIDEventSystem.Finder
    private let pause: Duration
    private let reads: OffPoolReader
    private var latest = LatestCapabilities()
    /// The way to the sampler for the run in progress, to say when a sensor gives nothing.
    private var requests: SourceRequests?
    /// The sensors each read asks. Once a sensor has answered for a part, the part stays covered for the rest of the
    /// run, as one failed read is no proof that the interface is gone (docs/decisions.md #30 d). Its readings are
    /// unknown while any sensor counted on is silent.
    private var sensors = CountedSensors()
    /// How many times the source was connected or let go, so a look begun before that is not kept after it.
    private var beginnings = 0
    /// How many reads were made since the source last asked to be asked because a sensor it counts on was silent, and
    /// since it last looked or asked for any reason.
    private var readsSinceTrouble = readsBetweenRequests
    private var readsSinceLook = 0

    /// Makes a source that reads this Mac's sensors.
    public init() {
        self.init(find: { HIDEventSystem.services(matching: $0) }, pause: .milliseconds(250))
    }

    /// Makes a source that finds sensors through `find`, on `reads`, waiting `pause` between a request's looks.
    init(
        find: @escaping HIDEventSystem.Finder,
        pause: Duration = .zero,
        reads: OffPoolReader = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.temperature")
    ) {
        self.find = find
        self.pause = pause
        self.reads = reads
    }

    /// Keeps the way to say that the sensors changed. A new run counts on none until a request has found them.
    public func connect(_ requests: SourceRequests) async {
        self.requests = requests
        sensors = CountedSensors()
        beginnings += 1
        readsSinceTrouble = Self.readsBetweenRequests
        readsSinceLook = 0
    }

    /// Drops every sensor, and with the last of them the system's client. The next request finds them anew.
    public func letGo() async {
        sensors.letGo()
        beginnings += 1
    }

    /// Reports which parts have sensors that give temperatures, reading each named sensor once to know. Unavailable
    /// when several looks find none, and no request in this run has found one before.
    ///
    /// A request that could not look, because it was cancelled or because a read ahead of it is stuck, learns nothing:
    /// it repeats the last answer. Before there is one, it reports a source that covers nothing yet, and the next read
    /// asks again. The same goes for one that was still looking when the source was told to let go.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        let beginning = beginnings
        guard let found = await look(), beginning == beginnings else {
            let last = latest.reported ?? SourceCapabilities(coverage: [:], rule: Self.rule)
            latest.answer(ask, with: last)
            return last
        }
        let answer = found.parts.isEmpty
            ? .unavailable(.interfaceMissing)
            : SourceCapabilities(coverage: TemperatureReadings.coverage(of: found.parts), rule: Self.rule)
        if latest.answer(ask, with: answer) {
            sensors = found
            readsSinceLook = 0
        }
        return answer
    }

    /// Reads every sensor the source counts on, once. A read in which none answers is one failed read. A read in which
    /// some do not leaves their part unknown.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let sensors = sensors
        let values = try await reads.run { sensors.temperatures() }
        askAgainIfDue(isWhole: !values.isEmpty && !values.values.joined().contains(nil))
        guard values.values.joined().contains(where: { $0 != nil }) else { throw .readFailed }
        let table = latest.table ?? TemperatureReadings.coverage(of: sensors.parts)
        return TemperatureReadings.readings(from: values, coverage: table)
    }

    /// Asks to be asked again when a read shows a reason to look: at once when a sensor counted on is silent, and about
    /// once a minute while one goes on being silent or is left out. Only reads count the time, so nothing is asked for
    /// while nobody looks.
    private func askAgainIfDue(isWhole: Bool) {
        readsSinceTrouble += 1
        readsSinceLook += 1
        let isDue = isWhole
            ? sensors.hasLeftOut && readsSinceLook >= Self.readsBetweenRequests
            : readsSinceTrouble >= Self.readsBetweenRequests
        guard isDue else { return }
        requests?.capabilitiesChanged()
        readsSinceTrouble = 0
        readsSinceLook = 0
    }

    /// Asks the sensors left out once more, then lists them all anew and looks until every one has given a temperature,
    /// up to `attempts` times, `pause` apart. Gives the sensors to count on from now on, or `nil` when it could not
    /// look. The pause suspends; it holds no thread.
    private func look() async -> CountedSensors? {
        let find = find
        let known = sensors
        do {
            var (found, look) = try await reads.run { (known.askingThoseLeftOut(), TemperatureLook().again(find)) }
            for _ in 1 ..< Self.attempts where !look.isSettled {
                // Checked before pausing, so a cancelled request stops whatever the pause.
                try Task.checkCancellation()
                try await Task.sleep(for: pause)
                let sofar = look
                look = try await reads.run { sofar.again(find) }
            }
            found.take(look)
            return found
        } catch {
            return nil
        }
    }
}
