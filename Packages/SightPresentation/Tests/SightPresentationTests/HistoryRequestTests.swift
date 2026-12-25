// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Which tier of the store each range reads, what is asked for, and the fall-back to a coarser tier when the store
/// refuses a range as too large (M1-13 plan §2).
@Suite(.hangCeiling)
struct HistoryRequestTests {
    typealias Fix = History

    @Test func `each range reads its tier`() {
        #expect(ChartRange.allCases.map(HistorySeries.resolution(for:)) == [
            .minute,
            .minute,
            .quarterHour,
            .quarterHour,
        ])
        #expect(HistorySeries.coarser(than: .minute) == .quarterHour)
        #expect(HistorySeries.coarser(than: .quarterHour) == .hour)
        #expect(HistorySeries.coarser(than: .hour) == nil)
    }

    /// A range asks for its window and one bucket before it, so its line reaches the left edge, up to now. Every range
    /// fits one read of the store (10,000 buckets).
    @Test(arguments: ChartRange.allCases)
    func `a range asks for its window and a bucket before it`(range: ChartRange) throws {
        let young = Fix.tail(Fix.readings(from: 0, to: 139, 0.5))
        let request = try #require(HistorySeries.request(for: range, now: Fix.now, tails: [young]))
        let window = range.window(endingAt: Fix.now)
        #expect(request.resolution == HistorySeries.resolution(for: range))
        #expect(request.range == DateInterval(
            start: window.start.addingTimeInterval(-request.resolution.interval),
            end: Fix.now
        ))
        #expect(request.resolution.bucketStarts(covering: request.range).count <= 10000)
    }

    /// An hour reads the store only for what the sampler does not hold: after a launch, the part of the hour before
    /// it. A tail read every five seconds may begin up to an interval and the slack after the window's start.
    @Test func `an hour reads the store only when the sampler holds less than the hour`() {
        let whole = Fix.tail(Fix.readings(from: -3456, to: 139, every: 5, 0.5), interval: 5)
        let young = Fix.tail(Fix.readings(from: 30, to: 139, 0.5))
        #expect(HistorySeries.request(for: .lastHour, now: Fix.now, tails: [whole]) == nil)
        #expect(HistorySeries.request(for: .lastHour, now: Fix.now, tails: [whole, young]) != nil)
        #expect(HistorySeries.request(for: .lastHour, now: Fix.now, tails: [Fix.tail([])]) != nil)
        #expect(HistorySeries.request(for: .last24Hours, now: Fix.now, tails: [whole]) != nil)
    }

    // MARK: Reading

    private static let metrics = [Fix.metric, MetricID(CPUMetric.user)]
    private static let request = HistoryRequest(
        range: DateInterval(start: Fix.at(-86460), end: Fix.now),
        resolution: .minute
    )

    /// Answers each request with the next of a script, and keeps the requests.
    private final class Script {
        var answers: [Result<[MetricID: RecordedHistory], HistoryReadError>]
        var asked: [HistoryResolution] = []

        init(_ answers: [Result<[MetricID: RecordedHistory], HistoryReadError>]) {
            self.answers = answers
        }

        func fetch(_ request: HistoryRequest) throws(HistoryReadError) -> [MetricID: RecordedHistory] {
            asked.append(request.resolution)
            return try answers.removeFirst().get()
        }
    }

    private static func recorded(_ resolution: HistoryResolution) -> [MetricID: RecordedHistory] {
        Dictionary(uniqueKeysWithValues: metrics.map { metric in
            (
                metric,
                RecordedHistory(metric: metric, resolution: resolution, buckets: [], gaps: [], recordedThrough: nil)
            )
        })
    }

    @Test func `a read gives each metric its history`() async {
        let script = Script([.success(Self.recorded(.minute))])
        let read = await HistorySeries.read(Self.request, of: Self.metrics + [Fix.metric]) { try script.fetch($0) }
        #expect(read == Dictionary(uniqueKeysWithValues: Self.recorded(.minute).map { (
            $0.key,
            StoredHistory.recorded($0.value)
        ) }))
        #expect(script.asked == [.minute])
    }

    @Test func `a range too large is read again at the next coarser tier`() async {
        let script = Script([
            .failure(.rangeTooLarge(buckets: 12000, limit: 10000)),
            .success(Self.recorded(.quarterHour)),
        ])
        let read = await HistorySeries.read(Self.request, of: Self.metrics) { try script.fetch($0) }
        #expect(script.asked == [.minute, .quarterHour])
        #expect(read[Fix.metric] == Self.recorded(.quarterHour)[Fix.metric].map(StoredHistory.recorded))
    }

    @Test func `a range too large at every tier is a failed read`() async {
        let tooLarge = Result<[MetricID: RecordedHistory], HistoryReadError>.failure(.rangeTooLarge(
            buckets: 1,
            limit: 0
        ))
        let script = Script([tooLarge, tooLarge, tooLarge])
        let read = await HistorySeries.read(Self.request, of: Self.metrics) { try script.fetch($0) }
        #expect(script.asked == [.minute, .quarterHour, .hour])
        #expect(read == [Fix.metric: .readFailed, MetricID(CPUMetric.user): .readFailed])
    }

    @Test func `a store that is not open or fails says so for every metric`() async {
        let closed = Script([.failure(.unavailable)])
        let failed = Script([.failure(.readFailed)])
        let missing = Script([.success([:])])
        #expect(await HistorySeries
            .read(Self.request, of: [Fix.metric]) { try closed.fetch($0) } == [Fix.metric: .unavailable])
        #expect(await HistorySeries
            .read(Self.request, of: [Fix.metric]) { try failed.fetch($0) } == [Fix.metric: .readFailed])
        #expect(await HistorySeries
            .read(Self.request, of: [Fix.metric]) { try missing.fetch($0) } == [Fix.metric: .readFailed])
    }

    /// After a fall-back, the series follows the history's own tier: a day read in quarter hours takes the sampler's
    /// tail in quarter hours too.
    @Test func `a day read at a coarser tier takes the tail at that tier`() {
        let stored = Fix.stored(
            .quarterHour,
            Fix.buckets(from: -1800, .quarterHour, [Fix.summary(0.2), Fix.summary(0.3)])
        )
        let tail = Fix.tail(Fix.readings(from: 0, to: 139, 0.5))
        let history = HistorySeries(range: .last24Hours, now: Fix.now, unit: .fraction, stored: stored, tail: tail)
        #expect(Fix.points(history) == [Fix.Point(-1350, 0.2), Fix.Point(-450, 0.3), Fix.Point(139, 0.5)])
    }
}
