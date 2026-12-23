// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Reads the temperatures of the chip's die, the battery and the SSD, from the sensors that are named for them
/// (docs/engineering/vitals/temperature.md).
///
/// The interface is not documented, so a macOS release can take it away, and a chip whose sensors have other names has
/// no temperatures here until its names are recorded. Either way the source is unavailable, or covers fewer parts.
///
/// A read waits on the hardware for tens of milliseconds, so every one runs off the shared pool (`OffPoolReader`), and
/// nothing is read on a schedule while nobody looks.
public actor TemperatureSource: MetricSource {
    /// Every two seconds while watched, and not at all otherwise.
    static let rule = SamplingRule(whileWatched: .seconds(2), otherwise: nil)

    /// How many times a request looks before it concludes what this Mac's sensors give.
    static let attempts = 3

    /// How many reads that are not whole come between two requests to be asked again: about a minute's worth.
    static let readsBetweenRequests = 30

    /// The source's identifier.
    public nonisolated let id = TemperatureMetric.source

    private let find: HIDEventSystem.Finder
    private let pause: Duration
    private let reads: OffPoolReader
    private var latest = LatestCapabilities()
    /// The way to the sampler for the run in progress, to say when a sensor the source counts on gives nothing.
    private var requests: SourceRequests?
    /// The sensors a request in this run found giving temperatures: the ones each read asks. From then on in the run a
    /// part stays covered when a request finds none for it, as one failed read is no proof that the interface is gone
    /// (docs/decisions.md #30 d). Its readings are unknown until its sensors answer, or are found again.
    private var counted: [TemperaturePart: [TemperatureSensor]] = [:]
    /// How many reads in a row were not whole.
    private var readsNotWhole = 0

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
        counted = [:]
        readsNotWhole = 0
    }

    /// Reports which parts have sensors that give temperatures, reading each named sensor once to know. Unavailable
    /// when several looks find none, and no request in this run has found one before.
    ///
    /// A request that could not look, because it was cancelled or because a read ahead of it is stuck, learns nothing:
    /// it repeats the last answer. Before there is one, it reports a source that covers nothing yet, and the next read
    /// asks again.
    public func capabilities() async -> SourceCapabilities {
        let ask = latest.ask()
        guard let look = await look() else {
            let last = latest.reported ?? SourceCapabilities(coverage: [:], rule: Self.rule)
            latest.answer(ask, with: last)
            return last
        }
        let found = Dictionary(grouping: look.answering, by: \.part)
        let sensors = counted.merging(found) { _, new in new }
        let answer = sensors.isEmpty
            ? .unavailable(.interfaceMissing)
            : SourceCapabilities(coverage: TemperatureReadings.coverage(of: sensors.keys), rule: Self.rule)
        if latest.answer(ask, with: answer) {
            counted = sensors
        }
        return answer
    }

    /// Reads every sensor the source counts on, once. A read in which none answers is one failed read. A read in which
    /// some do not leaves their part unknown. Either way the source asks to be asked again, at the first such read and
    /// about once a minute while they go on.
    public func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        let counted = counted
        let values = try await reads.run { counted.mapValues { $0.map { $0.celsius() } } }
        noteWhole(!values.isEmpty && !values.values.joined().contains(nil))
        guard values.values.joined().contains(where: { $0 != nil }) else { throw .readFailed }
        let table = latest.table ?? TemperatureReadings.coverage(of: counted.keys)
        return TemperatureReadings.readings(from: values, coverage: table)
    }

    /// Notes whether a read was whole, and asks to be asked again when it is time to.
    private func noteWhole(_ isWhole: Bool) {
        guard !isWhole else {
            readsNotWhole = 0
            return
        }
        if readsNotWhole.isMultiple(of: Self.readsBetweenRequests) {
            requests?.capabilitiesChanged()
        }
        readsNotWhole += 1
    }

    /// Looks for sensors until every one found has given a temperature, up to `attempts` times, `pause` apart; `nil`
    /// when it could not. The pause suspends; it holds no thread.
    private func look() async -> TemperatureLook? {
        let find = find
        var look = TemperatureLook()
        for attempt in 1 ... Self.attempts {
            let sofar = look
            do {
                look = try await reads.run { sofar.again(find) }
                guard !look.isSettled, attempt < Self.attempts else { return look }
                // Checked before pausing, so a cancelled request stops whatever the pause.
                try Task.checkCancellation()
                try await Task.sleep(for: pause)
            } catch {
                return nil
            }
        }
        return look
    }
}
