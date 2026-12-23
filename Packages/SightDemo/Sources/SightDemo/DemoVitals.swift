// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The demo hour: every source's table, facts and metrics, and which of its reads a clock time has reached.
///
/// The hour ends at the sample day's "now". A source is read on a grid that ends there, at its rule's interval while
/// watched: every second for most sources, so the hour holds 3,600 reads of each, oldest 3,599 seconds before now.
/// A read is worked out when it is asked for; nothing but the counters' running sums is kept.
struct DemoVitals: Sendable {
    /// The length of the hour, in seconds.
    static let hourSeconds = 3600

    /// One read of one source: which source, and how many seconds before "now".
    struct Read: Sendable {
        let source: Int
        let secondsBeforeNow: Int
    }

    /// The end of the hour: the sample day's "now".
    let now: Date
    /// Every source, in the order one second's reads are reported.
    let sources: [DemoSourceVitals]
    /// What each source can tell.
    let capabilities: [MetricSourceID: SourceCapabilities]
    private let sourceIndex: [MetricSourceID: Int]
    private let seriesIndex: [MetricID: (source: Int, series: Int)]

    /// The hour that ends at `now`, on a sample Mac.
    init(now: Date, mac: DemoMac = .laptop) {
        self.init(sources: SampleVitals.sources(now: now, mac: mac), now: now)
    }

    /// The hour of `sources` that ends at `now`.
    ///
    /// Each source is served once and each metric under one source: of a source listed twice the first is kept, and
    /// a metric that an earlier source or an earlier series already serves is left out of the later one. Every way of
    /// reading the hour below goes through the result, so they agree.
    init(sources given: [DemoSourceVitals], now: Date) {
        self.now = now
        var served: Set<MetricID> = []
        var sourceIndex: [MetricSourceID: Int] = [:]
        var seriesIndex: [MetricID: (source: Int, series: Int)] = [:]
        var sources: [DemoSourceVitals] = []
        for source in given where sourceIndex[source.id] == nil {
            let series = source.series.filter { served.insert($0.id).inserted }
            for (position, metric) in series.enumerated() {
                seriesIndex[metric.id] = (sources.count, position)
            }
            sourceIndex[source.id] = sources.count
            sources.append(source.serving(series))
        }
        self.sources = sources
        self.sourceIndex = sourceIndex
        self.seriesIndex = seriesIndex
        capabilities = Dictionary(uniqueKeysWithValues: sources.map { ($0.id, $0.capabilities) })
    }

    /// A source of the hour, or `nil` for one demo mode does not serve.
    func source(_ id: MetricSourceID) -> DemoSourceVitals? {
        sourceIndex[id].map { sources[$0] }
    }

    /// A metric of the hour and its source, or `nil` for one demo mode does not serve.
    func series(_ metric: MetricID) -> (source: DemoSourceVitals, series: DemoSeries)? {
        seriesIndex[metric].map { (sources[$0.source], sources[$0.source].series[$0.series]) }
    }

    /// The time of a read a number of seconds before "now".
    func time(secondsBeforeNow seconds: Int) -> Date {
        now.addingTimeInterval(-TimeInterval(seconds))
    }

    /// The seconds before "now" of a source's reads that a clock at `clockTime` has reached, that are less than an
    /// hour old at that time, and that are at or after `since`: oldest first.
    ///
    /// The same rule as the sampler's: a read is there once the clock reaches it and until it is an hour old. A source
    /// that cannot read on the sample Mac has none.
    func reads(of source: DemoSourceVitals, at clockTime: Date, since: Date = .distantPast) -> [Int] {
        guard source.capabilities.isAvailable else { return [] }
        let hour = Double(Self.hourSeconds)
        // How far the clock is behind "now". A read `s` seconds before now has been made when s >= behind, and is
        // less than an hour old when s < behind + 3600.
        // A clock time that is not a number, or is infinite, is outside the hour and has read nothing.
        let behind = now.timeIntervalSince(clockTime)
        guard behind > -hour, behind < hour else { return [] }
        // As the sampler answers, a `since` that is not a number asks for nothing; an infinite one is before every
        // read or after every one.
        let sinceAgo = now.timeIntervalSince(since)
        guard !sinceAgo.isNaN else { return [] }
        let newest = max(0, Int(behind.rounded(.up)))
        var oldest = min(Self.hourSeconds - 1, Int((behind + hour).rounded(.up)) - 1)
        // At or after `since`: s <= now - since.
        let sinceLimit = min(max(sinceAgo, -1), hour)
        oldest = min(oldest, Int(sinceLimit.rounded(.down)))
        let interval = source.interval
        let first = (newest + interval - 1) / interval * interval
        guard first <= oldest else { return [] }
        return Array(stride(from: oldest - oldest % interval, through: first, by: -interval))
    }

    /// One source's read a number of seconds before "now".
    func sample(of source: DemoSourceVitals, secondsBeforeNow seconds: Int) -> MetricSample {
        MetricSample(
            source: source.id,
            time: time(secondsBeforeNow: seconds),
            readings: source.readings(secondsBeforeNow: seconds)
        )
    }

    /// Every read of the hour later than `time`, in the order the sampler records them: by time, and within one
    /// second in the order of the sources. A source that cannot read on the sample Mac has none.
    func reads(after time: Date) -> [Read] {
        // A time that is not a number has no reads after it (the comparison is false for it); one that is infinitely
        // early is before every read, as the start of the hour is.
        let behind = now.timeIntervalSince(time)
        guard behind > 0 else { return [] }
        // Later than `time`: s < behind.
        let oldest = behind >= Double(Self.hourSeconds) ? Self.hourSeconds - 1 : Int(behind.rounded(.up)) - 1
        let reading = sources.enumerated().filter(\.element.capabilities.isAvailable)
        var reads: [Read] = []
        for seconds in stride(from: oldest, through: 0, by: -1) {
            for (index, source) in reading where seconds % source.interval == 0 {
                reads.append(Read(source: index, secondsBeforeNow: seconds))
            }
        }
        return reads
    }
}
