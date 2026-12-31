// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The demo vitals' history: thirty-one days that end at the sample day's "now", laid out as the metrics store lays
/// out what it has recorded (`docs/engineering/store.md` §2 to §5).
///
/// - **The tiers.** One bucket for every step of the resolution, on whole minutes, quarter hours and hours of UTC time.
///   Minutes are kept 48 hours, quarter hours 31 days and hours 365 days, as the store's defaults; the demo records
///   31 days, so an hourly read reaches no further than that. A bucket older than its tier keeps is unknown
///   (`notReported`), as the store's is once retention has deleted its rows.
/// - **A minute** is the mean, lowest, highest and last of the readings taken in it and the share of them that were
///   known. A quarter hour or an hour is the mean of the means of its minutes that have a reading, with their lowest
///   and highest, the last reading of the latest of them, and the share of its minutes that have one; a bucket that
///   has some of its minutes recorded and others not (the quarter hour in progress, or the one an absence cuts) is
///   what its recorded minutes say, with the share that tells how much.
/// - **What was read.** The last hour is the sample hour's own readings, on each source's grid, so a minute of it is
///   exactly what the store would hold had it recorded the hour as the sampler read it. Before it, a minute is four
///   readings, a quarter of a minute apart, of the same series carried back (`HistoryShape`, `BatteryHistory`,
///   `CounterHistory`): the history was recorded while nobody watched. A source that is read only while watched, as the
///   temperatures and the power of the chip's parts are, was not read then, so none of its minutes was recorded.
/// - **The absence.** Once, Sight was not running from 03:25 to 07:41 on the sample day (the Mac slept after the
///   bot's check at 03:10, and woke when its person opened it). Every source has a `notRunning` gap there and no
///   minute was recorded in it, so its minutes and the buckets it wholly covers are unknown and the two it cuts are
///   partly recorded.
/// - **How far it is recorded.** Up to the whole minute at or before the demo clock's time (and no later than "now"),
///   as the store records through the last minute it has pulled. Buckets after it are unknown.
///
/// Nothing is read from the Mac, and nothing reads a clock: the same call gives the same buckets everywhere.
struct DemoHistory: Sendable {
    /// The most buckets one read returns for one metric, as the store's.
    static let bucketLimit = 10000

    /// How long each tier is kept, as `StoreRetention.standard`.
    static let minuteRetention = TimeInterval(KeptRecord.vitalsMinutes.time.components.seconds)
    static let quarterHourRetention = TimeInterval(KeptRecord.vitalsQuarterHours.time.components.seconds)
    static let hourRetention = TimeInterval(KeptRecord.vitalsHours.time.components.seconds)

    /// How long the demo has recorded: the quarter-hour tier's retention.
    static let recordedDuration: TimeInterval = quarterHourRetention

    /// The stretch in which Sight was not running, as clock times of the sample day in seconds from midnight.
    static let absence = (from: SampleDay.at(3, 25), to: SampleDay.at(7, 41))

    /// The seconds into a minute at which a reading is taken before the sample hour.
    static let olderReads = [0, 15, 30, 45]

    let vitals: DemoVitals

    /// The start of the first hour that is recorded.
    let recordedSince: Date

    /// The absence, as every source's gap.
    let gap: ObservationGap?

    /// The history of `vitals`, which ends at its "now".
    init(vitals: DemoVitals) {
        self.vitals = vitals
        recordedSince = HistoryResolution.hour
            .bucketStart(atOrAfter: vitals.now.addingTimeInterval(-Self.recordedDuration))
        let sampleNow = SampleDay.now
        gap = ObservationGap(
            from: vitals.now.addingTimeInterval(-TimeInterval(sampleNow - Self.absence.from)),
            to: vitals.now.addingTimeInterval(-TimeInterval(sampleNow - Self.absence.to)),
            reason: .notRunning
        )
    }

    /// How far history is recorded when the demo clock stands at `clockTime`: the end of the last whole minute, or
    /// `nil` when nothing is yet.
    func recordedThrough(at clockTime: Date) -> Date? {
        let through = HistoryResolution.minute.bucketStart(containing: min(clockTime, vitals.now))
        return through > recordedSince ? through : nil
    }

    /// Each metric's buckets over a range at a resolution, as `VitalsHistoryProvider.history(of:in:resolution:)`.
    func history(
        of metrics: [MetricID],
        in range: DateInterval,
        resolution: HistoryResolution,
        clockTime: Date
    ) throws(HistoryReadError) -> [MetricID: RecordedHistory] {
        let starts = try Self.starts(covering: range, at: resolution)
        let through = recordedThrough(at: clockTime)
        let window = Window(
            now: vitals.now.timeIntervalSince1970,
            through: through?.timeIntervalSince1970 ?? -.infinity,
            since: recordedSince.timeIntervalSince1970,
            gap: gap.map { ($0.from.timeIntervalSince1970, $0.to.timeIntervalSince1970) }
        )
        var histories: [MetricID: RecordedHistory] = [:]
        for metric in metrics where histories[metric] == nil {
            let served = vitals.series(metric)
            let reader = served.map { reader(of: $0.source, $0.series) }
            histories[metric] = RecordedHistory(
                metric: metric,
                resolution: resolution,
                buckets: starts.map { start in
                    HistoryBucket(start: start, content: content(of: reader, at: start, resolution, window))
                },
                gaps: reader == nil ? [] : overlapping(starts, resolution).compactMap(RecordedGap.init),
                recordedThrough: through
            )
        }
        return histories
    }

    /// The metrics demo mode serves with a name, in the order of its tables.
    func metrics(named name: MetricName) -> [MetricID] {
        vitals.sources.flatMap { source in source.series.map(\.id).filter { $0.name == name } }
    }

    /// The buckets that cover a range, which `HistoryResolution.bucketStarts(covering:)` lists, counted first so a
    /// range too large is refused before any is made.
    private static func starts(covering range: DateInterval, at resolution: HistoryResolution) throws(HistoryReadError)
        -> [Date]
    {
        let first = resolution.bucketStart(containing: range.start).timeIntervalSince1970
        let end = resolution.bucketStart(atOrAfter: range.end).timeIntervalSince1970
        let steps = ((end - first) / resolution.interval).rounded()
        guard !steps.isNaN else { return [] }
        guard steps <= Double(bucketLimit) else {
            throw .rangeTooLarge(buckets: steps >= Double(Int.max) ? .max : Int(steps), limit: bucketLimit)
        }
        return resolution.bucketStarts(covering: range)
    }

    /// The gap, when it overlaps the buckets.
    private func overlapping(_ starts: [Date], _ resolution: HistoryResolution) -> [ObservationGap] {
        guard let gap, let first = starts.first, let last = starts.last else { return [] }
        let end = last.addingTimeInterval(resolution.interval)
        return gap.from < end && gap.to > first ? [gap] : []
    }
}

// MARK: - Reading a series

extension DemoHistory {
    /// The times a minute is judged by, as Unix seconds.
    struct Window {
        let now: Double
        /// The end of what is recorded.
        let through: Double
        /// The start of what is recorded.
        let since: Double
        /// The absence, or `nil`.
        let gap: (from: Double, to: Double)?

        /// Whether a minute that begins at `start` was recorded.
        func recorded(minute start: Double) -> Bool {
            guard start >= since, start < through else { return false }
            if let gap, start >= gap.from, start < gap.to {
                return false
            }
            return true
        }
    }

    /// One series as the history reads it: its grid, whether it is read while nobody watches, and what it reads past
    /// the hour.
    struct SeriesReader: Sendable {
        let interval: Int
        let isReadUnwatched: Bool
        let series: DemoSeries
        let counter: CounterHistory?

        /// What the series reads a number of seconds before "now".
        func value(at seconds: Int) -> Observed<Double> {
            if seconds > DemoVitals.hourSeconds {
                if let counter {
                    return .known(counter.count(secondsBeforeNow: seconds))
                }
                if let earlier = series.earlier {
                    return earlier(seconds)
                }
            }
            return series.reading(seconds)
        }
    }

    /// How far back a counter's table reaches, in seconds before "now": a fixed 32 days, so a counter's value at a time
    /// does not depend on where the hours of the demo's record happen to fall.
    static let counterReach = 32 * 86400

    func reader(of source: DemoSourceVitals, _ series: DemoSeries) -> SeriesReader {
        SeriesReader(
            interval: source.interval,
            isReadUnwatched: source.capabilities.rule.otherwise != nil,
            series: series,
            counter: series.counter.map {
                CounterHistory(counter: $0, uptime: Int(SampleVitals.uptime), reach: Self.counterReach)
            }
        )
    }

    /// What one bucket holds. A metric demo mode does not serve has no reader, and every bucket of it is unknown.
    func content(
        of reader: SeriesReader?,
        at start: Date,
        _ resolution: HistoryResolution,
        _ window: Window
    ) -> HistoryBucket.Content {
        guard let reader else { return .unknown(.notReported) }
        let first = start.timeIntervalSince1970
        switch resolution {
        case .minute:
            guard first >= window.now - Self.minuteRetention else { return .unknown(.notReported) }
            return MinuteCell.content(of: minute(reader, startingAt: first, window))
        case .quarterHour, .hour:
            let retention = resolution == .hour ? Self.hourRetention : Self.quarterHourRetention
            guard first >= window.now - retention else { return .unknown(.notReported) }
            let cells = (0 ..< resolution.minutes).map { minute(reader, startingAt: first + Double($0) * 60, window) }
            return MinuteCell.content(combining: cells, bucketMinutes: resolution.minutes)
        }
    }

    /// The minute that starts at a time, or `nil` when it was not recorded.
    func minute(_ reader: SeriesReader, startingAt start: Double, _ window: Window) -> MinuteCell? {
        guard window.recorded(minute: start) else { return nil }
        let ago = window.now - start
        let isInHour = ago <= Double(DemoVitals.hourSeconds)
        guard isInHour || reader.isReadUnwatched else { return nil }
        var tally = MinuteCell.Tally()
        if isInHour {
            // The hour's own grid: every read of the source that falls in the minute.
            let newest = Int(ago.rounded(.down))
            let oldest = max(0, Int((ago - 60).rounded(.down)) + 1)
            for seconds in stride(from: newest, through: oldest, by: -1) where seconds % reader.interval == 0 {
                tally.add(reader.value(at: seconds))
            }
        } else {
            // Before the hour: a read every quarter of a minute at the most, and a source that is read less often than
            // that is read when its grid says.
            let every = max(15, reader.interval)
            if Int(start / 60) % max(1, every / 60) == 0 {
                for offset in Self.olderReads where offset % every == 0 {
                    tally.add(reader.value(at: Int((ago - Double(offset)).rounded())))
                }
            }
        }
        return tally.cell
    }
}
