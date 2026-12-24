// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// A history store a test writes: each bucket's content from a closure, how far it has recorded, whether a read fails,
/// and whether a read is held. It counts the reads it answers.
actor FixtureHistory: VitalsHistoryProvider {
    typealias Content = @Sendable (MetricID, Date, HistoryResolution) -> HistoryBucket.Content

    private var content: Content
    private var recordedThrough: Date?
    private var failure: HistoryReadError?
    private var isHolding = false
    private var held: [CheckedContinuation<Void, Never>] = []
    private var holdWaiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []
    private var readWaiters: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []

    /// The resolutions of the reads answered, in order.
    private(set) var reads: [HistoryResolution] = [] {
        didSet {
            let ready = readWaiters.filter { $0.count <= reads.count }
            readWaiters.removeAll { $0.count <= reads.count }
            for entry in ready {
                entry.waiter.finish()
            }
        }
    }

    /// The metrics each read answered asked for, in order.
    private(set) var metricsRead: [Set<MetricID>] = []

    /// Makes a store whose buckets hold `content` and that has recorded through a time.
    init(recordedThrough: Date? = nil, content: @escaping Content = { _, _, _ in .unknown(.notReported) }) {
        self.recordedThrough = recordedThrough
        self.content = content
    }

    /// A store that knows every metric at one value in every bucket that ends by `through`, and nothing after.
    static func known(_ value: Double, through: Date) -> FixtureHistory {
        FixtureHistory(recordedThrough: through) { _, start, resolution in
            start.addingTimeInterval(resolution.interval) <= through ? History.summary(value) : History.unknown
        }
    }

    /// Forgets all it recorded, as a store that was erased.
    func erase() {
        content = { _, _, _ in .unknown(.notReported) }
        recordedThrough = nil
    }

    /// Makes every later read fail.
    func fail(with error: HistoryReadError) {
        failure = error
    }

    /// Makes each later read wait until `release()`, even one whose task is cancelled, as a read stuck on a disk would.
    /// A test that holds reads releases them before it ends.
    func hold() {
        isHolding = true
    }

    /// Returns once `count` reads are waiting on `hold()`, or the waiting task is cancelled.
    func waitUntilHeld(_ count: Int = 1) async {
        guard held.count < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        holdWaiters.append((count, continuation))
        for await _ in stream {}
    }

    /// Returns once `count` reads have been answered in all, or the waiting task is cancelled.
    func waitForReads(_ count: Int) async {
        guard reads.count < count else { return }
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        readWaiters.append((count, continuation))
        for await _ in stream {}
    }

    /// Lets every waiting read answer, and later ones answer at once.
    func release() {
        isHolding = false
        let waiting = held
        held = []
        for waiter in waiting {
            waiter.resume()
        }
    }

    private func waitIfHeld() async {
        guard isHolding else { return }
        await withCheckedContinuation { continuation in
            held.append(continuation)
            let ready = holdWaiters.filter { $0.count <= held.count }
            holdWaiters.removeAll { $0.count <= held.count }
            for entry in ready {
                entry.waiter.finish()
            }
        }
    }

    nonisolated var bucketLimit: Int {
        10000
    }

    func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution
    ) async throws(HistoryReadError) -> [MetricID: RecordedHistory] {
        await waitIfHeld()
        if let failure {
            throw failure
        }
        let starts = resolution.bucketStarts(covering: range)
        guard starts.count <= bucketLimit else {
            throw .rangeTooLarge(buckets: starts.count, limit: bucketLimit)
        }
        reads.append(resolution)
        metricsRead.append(Set(metrics))
        var histories: [MetricID: RecordedHistory] = [:]
        for metric in metrics {
            histories[metric] = RecordedHistory(
                metric: metric,
                resolution: resolution,
                buckets: starts.map { HistoryBucket(start: $0, content: content(metric, $0, resolution)) },
                gaps: [],
                recordedThrough: recordedThrough
            )
        }
        return histories
    }

    func metrics(named _: MetricName) throws(HistoryReadError) -> [MetricID] {
        []
    }
}
