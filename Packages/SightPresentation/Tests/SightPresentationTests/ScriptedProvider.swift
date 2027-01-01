// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightVitals
import Synchronization

/// A vitals provider whose tables, points, gaps and updates a test writes, and which keeps what it is told.
actor ScriptedProvider: VitalsProvider {
    private var table: [MetricSourceID: SourceCapabilities]
    /// What it holds, as recorded.
    private(set) var recording = ScriptedRecording()
    private var recordedGaps: [MetricSourceID: [ObservationGap]] = [:]
    private var streams: [AsyncStream<VitalsUpdate>.Continuation] = []
    private var knownFacts: [MetricSourceID: any VitalsFacts] = [:]
    private var unknownFacts: [MetricSourceID: UnknownReason] = [:]
    private let keepsTimeOrder: Bool
    private var leavesOutPointsAsked = false
    private var retainedFrom = Date.distantPast
    private var attentionWaiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []
    private var holding: Held?
    private var held: [CheckedContinuation<Void, Never>] = []
    private var holdWaiters: [AsyncStream<Void>.Continuation] = []

    /// Each metric's points asked for, and from when, in order, since the last `forgetPointReads()`.
    private(set) var pointReads: [(metric: MetricID, since: Date)] = []

    /// How many reads of points had been made when each subscriber came, in order.
    private(set) var pointReadsBeforeUpdates: [Int] = []

    /// Every attention the provider was given, in order.
    private(set) var attentions: [VitalsAttention] = [] {
        didSet {
            let ready = attentionWaiters.filter { $0.count <= attentions.count }
            attentionWaiters.removeAll { $0.count <= attentions.count }
            for entry in ready {
                entry.waiter.finish()
            }
        }
    }

    /// Makes a provider with the meter's three sources available on the standard rule, unless told otherwise. One
    /// that keeps time order records as the sampler's ring does: a point replaces every point at or after its time, as
    /// when the Mac's clock is set back.
    init(table: [MetricSourceID: SourceCapabilities] = ScriptedProvider.meterTable, keepsTimeOrder: Bool = false) {
        self.table = table
        self.keepsTimeOrder = keepsTimeOrder
    }

    /// CPU, memory and network, each covering the metrics the meter reads, read every second while watched.
    static let meterTable: [MetricSourceID: SourceCapabilities] = [
        MeterSources.cpu: SourceCapabilities(coverage: [CPUMetric.usage: .exact]),
        MeterSources.memory: SourceCapabilities(coverage: [
            MemoryMetric.usedShare: .exact,
            MemoryMetric.pressure: .exact,
        ]),
        MeterSources.network: SourceCapabilities(coverage: [
            NetworkMetrics.receivedRate: .exact, NetworkMetrics.sentRate: .exact, NetworkMetrics.connectivity: .exact,
        ]),
    ]

    // MARK: - Writing

    /// Records a sample's readings as points, and returns the update the sampler would publish for it.
    @discardableResult
    func record(_ sample: MetricSample) -> VitalsUpdate {
        recording.record(sample, keepingTimeOrder: keepsTimeOrder)
        return .sampled(sample)
    }

    /// Records samples in order, as `record(_:)` does each, in one call: a fixture's hour is thousands of them.
    @discardableResult
    func record(_ samples: [MetricSample]) -> [VitalsUpdate] {
        samples.map { record($0) }
    }

    /// Takes a recording made beforehand as what it holds, when it holds nothing yet, as if each of its samples had
    /// been recorded in order: the same points, without recording them again. Returns whether it took it.
    func adopt(_ made: ScriptedRecording) -> Bool {
        guard recording.isEmpty else { return false }
        recording = made
        return true
    }

    /// Records a gap of a source, and returns the update the sampler would publish for it.
    @discardableResult
    func record(_ gap: ObservationGap, of source: MetricSourceID) -> VitalsUpdate {
        recordedGaps[source, default: []].append(gap)
        return .missed(source, gap)
    }

    /// Forgets every point and gap it holds, and returns the update the sampler would publish for it.
    func eraseHistory() -> VitalsUpdate {
        recording = ScriptedRecording()
        recordedGaps = [:]
        return .historyErased
    }

    /// Replaces a source's capabilities, and returns the update the sampler would publish for it.
    @discardableResult
    func set(_ capabilities: SourceCapabilities, of source: MetricSourceID) -> VitalsUpdate {
        table[source] = capabilities
        return .capabilitiesChanged(source, capabilities)
    }

    /// Sets a source's facts, as last read.
    func set<Facts: VitalsFacts>(facts: Facts) {
        knownFacts[Facts.source] = facts
        unknownFacts[Facts.source] = nil
    }

    /// Says why a source's facts are not known. Facts never set are not covered.
    func setFacts(of source: MetricSourceID, unknown reason: UnknownReason) {
        knownFacts[source] = nil
        unknownFacts[source] = reason
    }

    /// Sends an update to every subscriber.
    func publish(_ update: VitalsUpdate) {
        for stream in streams {
            stream.yield(update)
        }
    }

    /// From now on gives only the points after a time asked from, and not the one at it, as no provider should: asked
    /// from the newest point it gave, it never gives that point again.
    func leaveOutPointsAsked() {
        leavesOutPointsAsked = true
    }

    /// Models a sampler whose oldest points have fallen out of memory between two reads.
    func keepPoints(from date: Date) {
        retainedFrom = date
    }

    /// Forgets the reads of points asked so far.
    func forgetPointReads() {
        pointReads = []
    }

    // MARK: - Waiting

    /// Returns once the provider has been given `count` attentions in all, or the waiting task is cancelled.
    func waitForAttentions(_ count: Int) async {
        guard attentions.count < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        attentionWaiters.append((count, continuation))
        for await _ in stream {}
    }

    /// The calls a test can hold.
    enum Held: Sendable {
        /// The capabilities, which every round and every begin asks for.
        case capabilities
        /// The metrics of a source, which only building a CPU detail asks for (its cores).
        case metrics
        /// The points of a metric since a time: the hour a chart's line begins from, and what is new of it.
        case points
    }

    /// Makes each later call of one kind, the capabilities unless told otherwise, wait until `release()`, so a test can
    /// act while a reader waits.
    func hold(_ call: Held = .capabilities) {
        holding = call
    }

    /// Returns once a call is waiting on `hold(_:)`, or the waiting task is cancelled.
    func waitUntilHeld() async {
        guard held.isEmpty else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        holdWaiters.append(continuation)
        for await _ in stream {}
    }

    /// Lets every waiting call answer, and later ones answer at once.
    func release() {
        holding = nil
        let waiting = held
        held = []
        for waiter in waiting {
            waiter.resume()
        }
    }

    // MARK: - VitalsProvider

    /// Waits until `release()` when calls of this kind are held.
    private func waitIfHeld(_ call: Held) async {
        guard holding == call else { return }
        await withCheckedContinuation { continuation in
            held.append(continuation)
            let waiting = holdWaiters
            holdWaiters = []
            for waiter in waiting {
                waiter.finish()
            }
        }
    }

    func capabilities() async -> [MetricSourceID: SourceCapabilities] {
        await waitIfHeld(.capabilities)
        return table
    }

    func latestSample(of _: MetricSourceID) -> MetricSample? {
        nil
    }

    /// The metrics of a source that have points, as recorded: the provider keeps no clock, so none leaves the hour.
    func metrics(of source: MetricSourceID) async -> Set<MetricID> {
        await waitIfHeld(.metrics)
        return Set(recording.sources.filter { $0.value == source && recording.points[$0.key]?.isEmpty == false }.keys)
    }

    func latest(of metric: MetricID) -> MetricPoint? {
        recording.points[metric]?.last
    }

    /// Held, it answers with what there was when it was asked.
    func points(of metric: MetricID, since date: Date) async -> [MetricPoint] {
        pointReads.append((metric, date))
        let points = recording.points[metric, default: []].filter { point in
            point.time >= retainedFrom && (point.time > date || (point.time == date && !leavesOutPointsAsked))
        }
        await waitIfHeld(.points)
        return points
    }

    func points(of metric: MetricID, last limit: Int) -> [MetricPoint] {
        Array(recording.points[metric, default: []].suffix(limit))
    }

    func gaps(of source: MetricSourceID, since date: Date) -> [ObservationGap] {
        recordedGaps[source, default: []].filter { $0.to >= date }
    }

    func facts<Facts: VitalsFacts>(_: Facts.Type) -> Observed<Facts> {
        if let facts = knownFacts[Facts.source] as? Facts {
            return .known(facts)
        }
        return .unknown(unknownFacts[Facts.source] ?? .notCovered)
    }

    func updates() -> AsyncStream<VitalsUpdate> {
        let (stream, continuation) = AsyncStream.makeStream(of: VitalsUpdate.self)
        streams.append(continuation)
        pointReadsBeforeUpdates.append(pointReads.count)
        return stream
    }

    func setAttention(_ attention: VitalsAttention) {
        attentions.append(attention)
    }
}

/// The points a scripted provider holds, each metric's in the order recorded, and the source each metric came from.
struct ScriptedRecording: Sendable, Equatable {
    private(set) var points: [MetricID: [MetricPoint]] = [:]
    private(set) var sources: [MetricID: MetricSourceID] = [:]

    var isEmpty: Bool {
        points.isEmpty && sources.isEmpty
    }

    /// Records a sample's readings as points. Keeping time order, as the sampler's ring does, a point replaces every
    /// point at or after its time.
    mutating func record(_ sample: MetricSample, keepingTimeOrder: Bool) {
        for (metric, reading) in sample.readings {
            if keepingTimeOrder {
                // Kept in time order, so the points at or after this one's time are the newest end.
                while let last = points[metric]?.last, last.time >= sample.time {
                    points[metric]?.removeLast()
                }
            }
            points[metric, default: []].append(MetricPoint(time: sample.time, value: reading))
            sources[metric] = sample.source
        }
    }
}

/// A clock a test moves by hand, as the provider's "now".
final class TestNow: Sendable {
    private let time: Mutex<Date>

    init(_ start: Date) {
        time = Mutex(start)
    }

    var now: Date {
        time.withLock { $0 }
    }

    func set(_ date: Date) {
        time.withLock { $0 = date }
    }

    /// The closure the feed and the readings take.
    var closure: @Sendable () -> Date {
        { self.now }
    }
}

/// Samples of the meter's three sources, as the sampler would date them: when each read began.
enum MeterSample {
    static func cpu(_ usage: Double?, at time: Date) -> MetricSample {
        MetricSample(source: MeterSources.cpu, time: time, readings: [MetricID(CPUMetric.usage): reading(usage)])
    }

    static func memory(_ share: Double?, pressure: MemoryPressure?, at time: Date) -> MetricSample {
        MetricSample(source: MeterSources.memory, time: time, readings: [
            MetricID(MemoryMetric.usedShare): reading(share),
            MetricID(MemoryMetric.pressure): reading(pressure.map { Double($0.rawValue) }),
        ])
    }

    static func network(received: Double?, sent: Double?, at time: Date) -> MetricSample {
        MetricSample(source: MeterSources.network, time: time, readings: [
            MetricID(NetworkMetrics.receivedRate): reading(received),
            MetricID(NetworkMetrics.sentRate): reading(sent),
        ])
    }

    private static func reading(_ value: Double?) -> Observed<Double> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }
}

/// A source that answers at once, can read, and reads nothing: stands in for the live sources.
struct StandInSource: MetricSource {
    let id: MetricSourceID

    func capabilities() async -> SourceCapabilities {
        SourceCapabilities(coverage: [:])
    }

    func sample(context _: SampleContext) async throws(SampleFailure) -> MetricReadings {
        [:]
    }
}
