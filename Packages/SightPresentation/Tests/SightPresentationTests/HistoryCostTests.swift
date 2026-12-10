// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// Measures what a chart's history costs to work out and to thin for drawing, against the M1-13 plan's estimate for
/// NFR-1. It runs only when asked for, in a release build, and records only times:
///
///     SIGHT_MEASURE=history swift test -c release -Xswiftc -enable-testing \
///         --package-path Packages/SightPresentation --filter HistoryCostTests
///
/// Each figure is the median and the slowest of 15 rounds, a round being the mean of 40 runs in a row. The figures in
/// docs/engineering/views.md §8.6 come from this test.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SIGHT_MEASURE"] == "history"))
struct HistoryCostTests {
    typealias Fix = History

    @Test func `working out and thinning a chart's history`() {
        let now = Fix.now
        let hourTail = Self.tail(now: now)
        let month = Self.stored(.last30Days, now: now)
        let day = Self.stored(.last24Hours, now: now)
        let rows = [
            Self.row("30 d: 2,882 quarter hours and an hour of one-second points into a series") {
                HistorySeries(range: .last30Days, now: now, unit: .fraction, stored: month, tail: hourTail)
            },
            Self.row("24 h: 1,442 minutes and an hour of one-second points into a series") {
                HistorySeries(range: .last24Hours, now: now, unit: .fraction, stored: day, tail: hourTail)
            },
            Self.row("1 h: an hour of one-second points into a series") {
                HistorySeries(range: .lastHour, now: now, unit: .fraction, stored: .notRead, tail: hourTail)
            },
            Self.row("Of which: putting 3,600 points in order (VitalSeries)") {
                VitalSeries(readInterval: 1, points: hourTail.series.points, gaps: hourTail.series.gaps)
            },
        ]
        let window = ChartRange.lastHour.window(endingAt: now)
        let metric = VitalMetric(unit: .fraction, availability: .available, series: hourTail.series)
        let lines = metric.lines(in: window)
        let monthSeries = HistorySeries(range: .last30Days, now: now, unit: .fraction, stored: month, tail: hourTail)
            .series
        let monthMetric = VitalMetric(unit: .fraction, availability: .available, series: monthSeries)
        let monthWindow = ChartRange.last30Days.window(endingAt: now)
        let thinning = [
            Self.row("Decimating the hour's lines (\(lines.joined().count) points) to 550 columns") {
                ChartDecimation.decimate(lines, in: window, columns: 550)
            },
            Self.row("The hour's lines, then decimated to 550 columns") {
                ChartDecimation.lines(of: metric, in: window, columns: 550)
            },
            Self.row("30 d: the series' lines (\(monthSeries.points.count) points), then decimated to 550 columns") {
                ChartDecimation.lines(of: monthMetric, in: monthWindow, columns: 550)
            },
        ]
        print("History cost, release build: median and slowest of 15 rounds of 40")
        print("| Work | Median | Slowest |")
        print("|---|---|---|")
        for row in rows + thinning {
            print(row)
        }
        let kept = ChartDecimation.decimate(lines, in: window, columns: 550).joined().count
        print("Points kept of the hour at 550 columns: \(kept)")
        #expect(kept <= 550 * 4)
    }

    /// One table row: what was timed, and the median and slowest time of one run.
    private static func row(_ label: String, _ work: () -> some Any) -> String {
        var rounds: [Duration] = []
        let clock = ContinuousClock()
        for _ in 0 ..< 15 {
            let start = clock.now
            for _ in 0 ..< 40 {
                blackHole(work())
            }
            rounds.append((clock.now - start) / 40)
        }
        rounds.sort()
        return "| \(label) | \(milliseconds(rounds[rounds.count / 2])) | \(milliseconds(rounds[rounds.count - 1])) |"
    }

    private static func milliseconds(_ duration: Duration) -> String {
        String(
            format: "%.3f ms",
            Double(duration.components.attoseconds) / 1e15 + Double(duration.components.seconds) * 1000
        )
    }

    /// An hour of one-second readings ending at now, with a few unknown readings and two short gaps.
    private static func tail(now: Date) -> HistoryTail {
        let start = now.addingTimeInterval(-3599)
        var points: [VitalPoint] = []
        var gaps: [ObservationGap] = []
        for second in 0 ..< 3600 {
            let time = start.addingTimeInterval(Double(second))
            if second % 1200 == 600 {
                if let gap = ObservationGap(from: time, to: time.addingTimeInterval(5), reason: .sourceFailed) {
                    gaps.append(gap)
                }
            }
            if second % 1200 >= 600, second % 1200 < 605 {
                continue
            }
            let value = 0.2 + 0.1 * sin(Double(second) / 60)
            points.append(VitalPoint(time: time, reading: second % 97 == 0 ? .unknown(.notReported) : .known(value)))
        }
        return HistoryTail(series: VitalSeries(readInterval: 1, points: points, gaps: gaps), slowestInterval: 5)
    }

    /// The store's answer for a range: every bucket known, but one in 50 unknown and one in 70 with no read due.
    private static func stored(_ range: ChartRange, now: Date) -> StoredHistory {
        guard let request = HistorySeries.request(for: range, now: now, tails: []) else { return .notRead }
        let buckets = request.resolution.bucketStarts(covering: request.range).enumerated().map { index, start in
            let content: HistoryBucket.Content = index % 50 == 7 ? .unknown(.notReported)
                : index % 70 == 3 ? .noReadDue : Fix.summary(0.2 + 0.1 * sin(Double(index) / 30))
            return HistoryBucket(start: start, content: content)
        }
        return .recorded(RecordedHistory(
            metric: Fix.metric,
            resolution: request.resolution,
            buckets: buckets,
            gaps: [],
            recordedThrough: HistoryResolution.minute.bucketStart(containing: now.addingTimeInterval(-70))
        ))
    }
}

/// Keeps a result alive so the optimizer cannot drop the work that made it.
@inline(never)
private func blackHole(_ value: some Any) {
    withExtendedLifetime(value) {}
}
