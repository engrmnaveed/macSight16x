// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What the CPU detail takes and what it makes of it: the big number and the rows under it, the peak the chart names,
/// the states a source can be in, the cores, the table's two kinds, and the rules the input keeps (B17, F7; copy guide
/// §5, §7). Nothing here draws.
struct CPUDetailModelTests {
    private let formatter = FixedRendering.formatter
    /// The narrow no-break space the system puts before "AM" and "PM".
    private let nnbsp = "\u{202F}"
    private let now = CPUDetailSamples.now

    private func model(_ detail: CPUDetail = CPUDetailSamples.detail()) -> CPUDetailModel {
        CPUDetailModel(detail, formatter: formatter)
    }

    // MARK: The big number and its second line

    @Test func `the calm detail says 23 percent of 12 cores`() {
        let now = model().now
        #expect(now.usage.shown == .text("23%"))
        #expect(now.ofCores == "of 12 cores")
        #expect(now.user.shown == .text("17%"))
        #expect(now.system.shown == .text("6%"))
        #expect(now.loads.map(\.shown) == [.text("2.41"), .text("2.18"), .text("1.96")])
        #expect(now.uptime.shown == .text("6 days"))
    }

    /// A Mac has at least one core: a count that is not known or cannot be right leaves the words out, and is never
    /// written as "of 0 cores".
    nonisolated static let coreCounts: [(Observed<Int>, String?)] = [
        (.known(12), "of 12 cores"), (.known(1), "of 1 core"), (.known(2), "of 2 cores"),
        (.known(1000), "of 1,000 cores"), (.known(0), nil), (.known(-3), nil),
        (.unknown(.notReported), nil), (.unknown(.notCovered), nil),
    ]

    @Test(arguments: coreCounts)
    func `the second line counts cores in words, or says nothing`(count: Observed<Int>, expected: String?) {
        #expect(CPUDetailModel.coreCount(count, formatter: formatter).shown == expected)
        #expect((expected == nil) == (CPUDetailModel.coreCount(count, formatter: formatter).spoken == nil))
    }

    // MARK: Load averages

    /// Three of the same state without a value say it once, as the dropdown's do; with values, all three show.
    @Test func `load averages in one state without a value are shown once`() {
        let notRead = VitalReadout(shown: .placeholderBlock, spoken: "not read yet")
        #expect(CPUDetailModel.loads([notRead, notRead, notRead]) == [notRead])
        let calm = model().now.loads
        #expect(calm.count == 3)
        #expect(CPUDetailModel.loads(calm) == calm)
    }

    @Test func `no load averages at all is one not read yet`() {
        let loads = CPUDetailModel.loads([])
        #expect(loads.map(\.shown) == [.placeholderBlock])
        #expect(loads.map(\.spoken) == ["not read yet"])
    }

    @Test func `the loading detail has one block for the load averages and the unavailable one one word`() {
        #expect(model(CPUDetailSamples.loading).now.loads.map(\.shown) == [.placeholderBlock])
        #expect(model(CPUDetailSamples.unavailable).now.loads.map(\.shown) == [.word("Unavailable")])
    }

    // MARK: Uptime

    nonisolated static let uptimes: [(Double, String)] = [
        (0, "0 seconds"), (45, "45 seconds"), (3600, "1 h"), (86400, "1 day"),
        (6 * 86400 + 4 * 3600, "6 days"), (40 * 86400, "40 days"),
    ]

    @Test(arguments: uptimes)
    func `uptime is a duration like any other, from the boot time to now`(seconds: Double, expected: String) {
        let uptime = CPUDetailModel.uptime(
            bootTime: .known(now.addingTimeInterval(-seconds)),
            now: now,
            formatter: formatter
        )
        #expect(uptime.shown == .text(expected))
        #expect(uptime.spoken == expected)
    }

    /// A boot time after now, or a thousand years ago, cannot be right: "—", never a negative or absurd duration.
    nonisolated static let impossibleUptimes: [Double] = [-10, 1000 * 365 * 86400, 1e300, .infinity, -.infinity, .nan]

    @Test(arguments: impossibleUptimes)
    func `an uptime that cannot be right is a dash`(seconds: Double) {
        let uptime = CPUDetailModel.uptime(
            bootTime: .known(Date(timeIntervalSinceReferenceDate: now.timeIntervalSinceReferenceDate - seconds)),
            now: now,
            formatter: formatter
        )
        #expect(uptime.shown == .invalid)
        #expect(uptime.spoken == "no valid reading")
    }

    @Test func `an uptime not read yet is a block and one not covered is a word`() {
        let notRead = CPUDetailModel.uptime(bootTime: .unknown(.notReported), now: now, formatter: formatter)
        #expect(notRead.shown == .placeholderBlock)
        #expect(notRead.spoken == "not read yet")
        let notCovered = CPUDetailModel.uptime(bootTime: .unknown(.notCovered), now: now, formatter: formatter)
        #expect(notCovered.shown == .word("Unavailable"))
        #expect(notCovered.spoken == "not available")
    }

    // MARK: The peak

    /// A line of readings at seconds before now.
    private func line(_ readings: [(ago: Double, value: Double)], unit: VitalUnit = .fraction) -> SystemMetricLine {
        let points = readings.map { VitalPoint(time: now.addingTimeInterval(-$0.ago), reading: .known($0.value)) }
        return SystemMetricLine(VitalMetric(
            unit: unit,
            availability: .available,
            series: VitalSeries(readInterval: nil, points: points)
        ))
    }

    private func peak(_ line: SystemMetricLine, range: ChartRange = .lastHour) -> String? {
        CPUDetailModel.peak(of: line, in: range.window(endingAt: now), now: now, formatter: formatter)
    }

    @Test func `the sample hour's peak is 71 percent at 9 14 AM, as the frame names it`() {
        #expect(model().history.peak == "Peak 71% at 9:14\(nnbsp)AM")
    }

    @Test func `a peak today is a time, and on another day it names the day`() {
        let today = line([(3000, 0.2), (2880, 0.71), (60, 0.3)])
        #expect(peak(today) == "Peak 71% at 9:14\(nnbsp)AM")
        // 20 hours and 30 minutes ago is 1:32 PM yesterday.
        let yesterday = line([(20 * 3600 + 30 * 60, 0.53), (3600, 0.2)])
        #expect(peak(yesterday, range: .last24Hours) == "Peak 53% yesterday at 1:32\(nnbsp)PM")
        // Three days and 48 minutes before 10:02 AM is 9:14 AM, three days earlier.
        let older = line([(3 * 86400 + 48 * 60, 0.71), (3600, 0.2)])
        #expect(peak(older, range: .last7Days) == "Peak 71% Nov 29 at 9:14\(nnbsp)AM")
    }

    /// The highest reading the chart draws; the earliest when two are equal.
    @Test func `a tie is the earliest peak`() {
        #expect(peak(line([(3000, 0.5), (1800, 0.5), (600, 0.4)])) == "Peak 50% at 9:12\(nnbsp)AM")
    }

    @Test func `a peak that rounds to none is under one percent`() {
        #expect(peak(line([(3000, 0.004), (600, 0.002)])) == "Peak <1% at 9:12\(nnbsp)AM")
    }

    /// Nothing is drawn where nothing was read, so nothing is named: no known reading in the range, no peak.
    @Test func `a range with no reading has no peak`() {
        #expect(peak(line([])) == nil)
        // The only reading is older than the hour.
        #expect(peak(line([(7200, 0.9)])) == nil)
        let unknown = SystemMetricLine(VitalMetric(
            unit: .fraction,
            availability: .available,
            series: VitalSeries(readInterval: nil, points: [
                VitalPoint(time: now.addingTimeInterval(-600), reading: .unknown(.notReported)),
            ])
        ))
        #expect(peak(unknown) == nil)
    }

    /// A reading that cannot be right is never the peak: it is not drawn, so it is not named.
    @Test func `a reading that cannot be right is not a peak`() {
        let line = line([(3000, 0.3), (1800, 7.5), (600, 0.2)])
        #expect(peak(line) == "Peak 30% at 9:12\(nnbsp)AM")
    }

    /// The peak is the whole Mac's use, user and system together, not either line's.
    @Test func `the peak is read from usage, not from user or system`() {
        let calm = CPUDetailSamples.detail()
        let detail = CPUDetail(
            now: now,
            range: .lastHour,
            usage: line([(3600, 0.1), (3000, 0.9), (600, 0.3), (0, 0.1)]),
            user: line([(3600, 0.06), (3000, 0.5), (600, 0.2), (0, 0.06)]),
            system: line([(3600, 0.04), (3000, 0.4), (600, 0.1), (0, 0.04)]),
            cores: calm.cores,
            loadAverages: calm.loadAverages,
            coreCount: calm.coreCount,
            bootTime: calm.bootTime,
            topUsers: calm.topUsers
        )
        #expect(model(detail).history.peak == "Peak 90% at 9:12\(nnbsp)AM")
    }

    /// With no source to read, no peak is named.
    @Test func `a source that cannot be read names no peak`() {
        #expect(model(CPUDetailSamples.unavailable).history.peak == nil)
        #expect(model(CPUDetailSamples.loading).history.peak == nil)
        // Readings from before the source went away are not drawn, so they are not named.
        let points = [VitalPoint(time: now.addingTimeInterval(-600), reading: .known(0.9))]
        let stale = SystemMetricLine(VitalMetric(
            unit: .fraction,
            availability: .unavailable(.needsMoreAccess),
            series: VitalSeries(readInterval: nil, points: points)
        ))
        #expect(peak(stale) == nil)
    }

    // MARK: States of the source

    @Test func `the sources tell loading, unavailable and normal apart`() {
        #expect(model().state == .normal)
        #expect(model(CPUDetailSamples.collecting).state == .normal)
        #expect(model(CPUDetailSamples.loading).state == .loading)
        #expect(model(CPUDetailSamples.unavailable).state == .unavailable(.notSupportedBySystem))
        #expect(model(CPUDetailSamples.unavailable).unavailableNote == "Not available on this version of macOS.")
    }

    /// One answering source is enough to draw: the state is unavailable only when every source says it cannot read.
    @Test func `one source that can read keeps the page normal`() {
        let calm = CPUDetailSamples.detail()
        let gone = SystemMetricLine(VitalMetric(
            unit: .fraction,
            availability: .unavailable(.needsMoreAccess),
            series: .empty
        ))
        let detail = CPUDetail(
            now: now, range: .lastHour, usage: calm.usage, user: gone, system: calm.system, cores: calm.cores,
            loadAverages: calm.loadAverages, coreCount: calm.coreCount, bootTime: calm.bootTime,
            topUsers: calm.topUsers
        )
        #expect(model(detail).state == .normal)
        let keys = model(detail).history.keys.map(\.state)
        #expect(keys == [.unavailable(.needsMoreAccess), .available])
    }

    @Test func `an unavailable source with no cause says Not available`() {
        let calm = CPUDetailSamples.detail()
        let gone = SystemMetricLine(VitalMetric(unit: .fraction, availability: .unavailable(nil), series: .empty))
        let detail = CPUDetail(
            now: now, range: .lastHour, usage: gone, user: gone, system: gone, cores: [], loadAverages: [],
            coreCount: .unknown(.notReported), bootTime: calm.bootTime, topUsers: nil
        )
        #expect(model(detail).unavailableNote == "Not available.")
        #expect(model(detail).table == nil)
    }

    // MARK: The chart

    @Test func `the chart draws user solid and system dashed over the range, with a key for each`() {
        let history = model().history
        #expect(history.lines.map(\.style) == [.first, .second])
        #expect(history.keys.map(\.label) == ["User", "System"])
        #expect(history.keys.map(\.style) == [.first, .second])
        #expect(history.keys.map(\.state) == [.available, .available])
        #expect(history.title == "Last hour")
        #expect(history.lines[0].metric == CPUDetailSamples.detail().user.drawn)
    }

    nonisolated static let titles: [(ChartRange, String)] = [
        (.lastHour, "Last hour"), (.last24Hours, "Last 24 hours"), (.last7Days, "Last 7 days"),
        (.last30Days, "Last 30 days"),
    ]

    @Test(arguments: titles)
    func `the title names the range`(range: ChartRange, title: String) {
        #expect(model(CPUDetailSamples.detail(range)).history.title == title)
    }

    /// Five time labels, the last "now": clock times for a day, days for a week.
    @Test func `the time labels are five, evenly spaced, the last now`() {
        let hour = model().history.axis
        #expect(hour.map(\.text) == ["9:02\(nnbsp)AM", "9:17\(nnbsp)AM", "9:32\(nnbsp)AM", "9:47\(nnbsp)AM", "now"])
        #expect(hour.map(\.position) == [0, 0.25, 0.5, 0.75, 1])
        let week = model(CPUDetailSamples.detail(.last7Days)).history.axis
        #expect(week.map(\.text) == ["Nov 25", "Nov 27", "Nov 28", "Nov 30", "now"])
    }

    /// A break in a line is drawn as nothing and explained once; the caption says where a record begins.
    @Test func `a week has a break and the sentence for it, and a record that begins late says since when`() {
        #expect(model().history.hasBreaks == false)
        #expect(model().history.caption == nil)
        #expect(model(CPUDetailSamples.detail(.last7Days)).history.hasBreaks)
        #expect(model(CPUDetailSamples.collecting).history.caption == "Recorded since 9:57\(nnbsp)AM")
        #expect(model(CPUDetailSamples.collecting).isCollecting)
    }

    /// An unknown is a gap, never a zero: the unknown reading splits the line in two, and two readings at one time
    /// are one point.
    @Test func `the chart breaks at an unknown reading and joins two readings at one time`() throws {
        let window = ChartRange.lastHour.window(endingAt: now)
        func point(_ ago: Double, _ reading: Observed<Double>) -> VitalPoint {
            VitalPoint(time: now.addingTimeInterval(-ago), reading: reading)
        }
        let series = VitalSeries(readInterval: nil, points: [
            point(3000, .known(0.2)), point(2400, .known(0.3)),
            point(1800, .unknown(.notReported)),
            point(1200, .known(0.4)), point(600, .known(0.5)), point(600, .known(0.6)),
        ])
        let broken = SystemMetricLine(VitalMetric(unit: .fraction, availability: .available, series: series))
        let calm = CPUDetailSamples.detail()
        let detail = CPUDetail(
            now: now, range: .lastHour, usage: broken, user: broken, system: calm.system, cores: calm.cores,
            loadAverages: calm.loadAverages, coreCount: calm.coreCount, bootTime: calm.bootTime,
            topUsers: nil
        )
        let user = try #require(model(detail).history.lines.first)
        let lines = SystemChartGeometry.lines(
            of: user.metric,
            in: window,
            scale: .fraction,
            size: CGSize(width: 3600, height: 96),
            columns: 3600
        )
        #expect(lines.map(\.count) == [2, 2], "the unknown splits the line, and 0.5 and 0.6 at one time are one")
        #expect(lines[1].last?.y == (1 - 0.6) * 96, "the later of two readings at one time stands")
    }

    // MARK: The cores

    @Test func `each core is its share now, and a core with no reading is nil, never zero`() {
        let values = model().cores.values
        #expect(values == CPUDetailSamples.frameCores.map(Optional.some))
        let silent = model(CPUDetailSamples.veryMuch).cores.values
        #expect(silent.count == 32)
        #expect(silent[6] == nil)
        #expect(silent.compactMap(\.self).count == 31)
    }

    @Test func `no cores at all is not read yet, never 0 cores`() {
        #expect(model(CPUDetailSamples.loading).cores.values.isEmpty)
        #expect(model(CPUDetailSamples.loading).cores.spoken == SpokenElement(label: "Cores", value: "not read yet"))
    }
}
