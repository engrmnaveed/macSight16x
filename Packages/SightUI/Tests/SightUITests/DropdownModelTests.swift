// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The dropdowns' inputs (A7a, A7b): the samples and their coding, the chart's scale, the new units, the headers'
/// second lines, and the bars beside a figure and of installed memory. The top users' list is in
/// `ProcessListTests`, what VoiceOver reads in `DropdownSpokenTests`.
@MainActor
struct DropdownModelTests {
    private let formatter = VitalsFixture.formatter
    private nonisolated static let gigabyte = 1_073_741_824.0

    @Test func `the samples survive coding unchanged`() throws {
        for dropdown in [MetricDropdown.cpu(DropdownSamples.cpu), .cpu(DropdownSamples.cpuStates)]
            + [.memory(DropdownSamples.memory), .memory(DropdownSamples.memoryStates)]
        {
            let decoded = try JSONDecoder().decode(MetricDropdown.self, from: JSONEncoder().encode(dropdown))
            #expect(decoded == dropdown)
        }
    }

    @Test func `the chart shows the hour before now`() {
        let window = DropdownSamples.cpu.window
        #expect(window.end == DropdownSamples.now)
        #expect(window.duration == 3600)
    }

    // MARK: The chart's scale

    /// A peak in a unit, and the top of the chart that draws it.
    struct Ceiling: Sendable {
        let peak: Double
        let unit: VitalUnit
        let top: Double
    }

    /// A share stays 0 to 100 percent (views.md §2); another unit's top is the smallest of 1, 1.2, 1.5, 2, 2.5, 3, 4,
    /// 5, 6 and 8 times a power of ten, in the unit it is written in, that leaves a tenth of the height above the
    /// peak, and never below the unit's floor.
    @Test(arguments: [
        Ceiling(peak: 9.8 * gigabyte, unit: .memoryBytes, top: 12 * gigabyte), // A7b's axis
        Ceiling(peak: 10.8 * gigabyte, unit: .memoryBytes, top: 12 * gigabyte), // exactly a tenth above
        Ceiling(peak: 10.9 * gigabyte, unit: .memoryBytes, top: 15 * gigabyte),
        Ceiling(peak: 4.4 * gigabyte, unit: .memoryBytes, top: 5 * gigabyte),
        Ceiling(peak: 4_200_000, unit: .bytesPerSecond, top: 5_000_000),
        Ceiling(peak: 999_000, unit: .bytesPerSecond, top: 1_200_000),
        Ceiling(peak: 310_000, unit: .bytesPerSecond, top: 400_000),
        Ceiling(peak: 2_100_000, unit: .bytes, top: 2_500_000),
        Ceiling(peak: 5_300_000, unit: .bytes, top: 6_000_000),
        Ceiling(peak: 7_000_000, unit: .bytes, top: 8_000_000),
        Ceiling(peak: 50000, unit: .bytesPerSecond, top: 100_000), // the rate floor
        Ceiling(peak: 0, unit: .memoryBytes, top: 102_400), // the floor, in memory's units
        Ceiling(peak: .nan, unit: .bytes, top: 100_000),
        Ceiling(peak: 2.41, unit: .load, top: 3),
        Ceiling(peak: 9.9, unit: .load, top: 12),
        Ceiling(peak: 0.7, unit: .load, top: 1),
    ])
    func `a chart's top leaves room above its peak`(ceiling: Ceiling) {
        let top = SparklineScale.chartTop(peak: ceiling.peak, unit: ceiling.unit)
        #expect(abs(top - ceiling.top) <= ceiling.top * 1e-12, "\(ceiling.peak) has a top of \(top)")
    }

    @Test func `a chart's scale is fixed for shares and rounded up for sizes`() {
        let window = DropdownSamples.memory.window
        #expect(SparklineScale.chart(by: [DropdownSamples.user], in: window) == .fraction)
        let memory = DropdownSamples.memory
        let scale = SparklineScale.chart(by: [memory.app, memory.wired, memory.compressed], in: window)
        #expect(scale.top == 12 * Self.gigabyte, "the app line peaks at 9.8 GB, under A7b's top of 12")
        let idle = VitalMetric(unit: .memoryBytes, availability: .available, series: VitalsFixture.flat(10))
        #expect(SparklineScale.chart(by: [idle], in: VitalsFixture.window).top == 102_400)
    }

    // MARK: Units

    @Test func `memory is written in binary units and a load with two decimals`() {
        let memory = VitalReadout(
            metric: VitalsFixture.metric(.memoryBytes, VitalsFixture.flat(9.8 * Self.gigabyte)),
            window: VitalsFixture.window,
            scale: .fraction,
            formatter: formatter
        )
        guard case let .quantity(quantity) = memory.shown else {
            Issue.record("memory is shown as a number and a unit, not \(memory.shown)")
            return
        }
        #expect(quantity.text == "9.8 GB")
        #expect(memory.spoken.hasPrefix("9.8 gigabytes"))
        let load = VitalReadout(
            metric: VitalsFixture.metric(.load, VitalsFixture.flat(2.41)),
            window: VitalsFixture.window,
            scale: .fraction,
            formatter: formatter
        )
        #expect(load.shown == .text("2.41"))
        #expect(load.spoken.hasPrefix("2.41"))
    }

    /// A share above zero that rounds to zero is shown "<1%" and read "less than 1%".
    @Test func `a small share is shown and read as under one percent`() {
        let readout = VitalReadout(
            metric: VitalsFixture.metric(.fraction, VitalsFixture.flat(0.004)),
            window: VitalsFixture.window,
            scale: .fraction,
            formatter: formatter
        )
        #expect(readout.shown == .text("<1%"))
        #expect(readout.spoken == "less than 1%")
    }

    // MARK: The headers' second lines

    /// A Mac has at least one core: a count of zero is no reading, never "0 cores".
    @Test func `the core count is never zero cores`() {
        let cpu = DropdownSamples.cpu
        let detail = { (count: Observed<Int>) in
            CPUDropdown(
                usage: cpu.usage,
                user: cpu.user,
                system: cpu.system,
                cores: cpu.cores,
                loadAverages: cpu.loadAverages,
                coreCount: count,
                bootTime: cpu.bootTime,
                topUsers: cpu.topUsers,
                now: cpu.now
            ).detail(formatter)
        }
        #expect(detail(.known(12)) == DropdownDetail("12 cores"))
        #expect(detail(.known(1)) == DropdownDetail("1 core"))
        #expect(detail(.known(0)) == nil)
        #expect(detail(.known(-2)) == nil)
        #expect(detail(.unknown(.notReported)) == nil)
    }

    /// Installed memory is written whole (decision #32); memory used above installed memory cannot be right and takes
    /// the dash.
    @Test func `memory used is written against installed memory`() {
        let detail = { (used: Double, installed: Observed<Int64>) in
            memory(used: used, installed: installed).detail(formatter)
        }
        #expect(detail(14.6 * Self.gigabyte, .known(Int64(24 * Self.gigabyte)))
            == DropdownDetail(shown: "15 GB used of 24 GB", spoken: "15 gigabytes used of 24 gigabytes"))
        #expect(detail(30 * Self.gigabyte, .known(Int64(24 * Self.gigabyte)))
            == DropdownDetail(shown: "— used of 24 GB", spoken: "no valid reading used of 24 gigabytes"))
        #expect(detail(5 * Self.gigabyte, .unknown(.notReported)) == nil)
    }

    /// A memory dropdown with a used figure, an installed size and the three parts, each read across the fixtures'
    /// window, or not read yet where `nil`.
    private func memory(used: Double, installed: Observed<Int64>, parts: [Double?] = [1, 1, 1]) -> MemoryDropdown {
        let sample = DropdownSamples.memory
        let metric = { (value: Double?) in
            value.map { VitalsFixture.metric(.memoryBytes, VitalsFixture.flat($0)) }
                ?? VitalMetric(unit: .memoryBytes, availability: .available, series: .empty)
        }
        return MemoryDropdown(
            usedShare: sample.usedShare,
            used: metric(used),
            app: metric(parts[0]),
            wired: metric(parts[1]),
            compressed: metric(parts[2]),
            swapUsed: sample.swapUsed,
            swapTotal: sample.swapTotal,
            pressure: sample.pressure,
            installed: installed,
            topUsers: sample.topUsers,
            now: VitalsFixture.window.end
        )
    }

    // MARK: Bars

    /// A top user's bar is its share of the Mac's figure; a figure above it fills the bar and reads no share; a
    /// figure or whole that cannot be right in its unit has no bar and no share (decision #37 d).
    @Test func `a top user's bar never reads a share above the whole or one that cannot be right`() {
        #expect(RowBar(figure: 0.05, whole: 0.25, unit: .fraction) == RowBar(filled: 0.2, spokenShare: 0.2))
        #expect(RowBar(figure: 0.1, whole: 0.1, unit: .fraction) == RowBar(filled: 1, spokenShare: 1))
        #expect(RowBar(figure: 0.13, whole: 0.1, unit: .fraction) == RowBar(filled: 1, spokenShare: nil))
        #expect(RowBar(figure: 0.1, whole: 0, unit: .fraction) == RowBar(filled: 1, spokenShare: nil))
        #expect(RowBar(figure: 4e9, whole: 2e9, unit: .memoryBytes) == RowBar(filled: 1, spokenShare: nil))
        #expect(RowBar(figure: 0, whole: 0, unit: .fraction) == nil)
        #expect(RowBar(figure: 1.5, whole: 0.1, unit: .fraction) == nil, "a share above 100% cannot be right")
        #expect(RowBar(figure: -0.02, whole: 0.1, unit: .fraction) == nil)
        #expect(RowBar(figure: .nan, whole: 0.1, unit: .fraction) == nil)
        #expect(RowBar(figure: .infinity, whole: 1e9, unit: .memoryBytes) == nil)
        #expect(RowBar(figure: 0.05, whole: nil, unit: .fraction) == nil)
        #expect(RowBar(figure: 0.05, whole: -1, unit: .fraction) == nil)
    }

    @Test func `a bar's parts never run past its end`() {
        let parts = [0.5, 0.4, 0.3, -0.1, .nan].map { ShareBar.Part(share: $0, fill: .neutral) }
        let widths = ShareBar.widths(parts, total: 100)
        #expect(zip(widths, [50, 40, 10, 0, 0] as [CGFloat]).allSatisfy { abs($0 - $1) < 1e-9 })
    }

    /// Twelve cores take the frame's 16 pt each; thirty-two share the 324 pt with 2 pt between them.
    @Test(arguments: [(12, 16.0), (32, (324.0 - 62) / 32), (1, 16), (0, 0)] as [(Int, CGFloat)])
    func `core bars share the width`(count: Int, expected: CGFloat) {
        #expect(abs(CoreBars.barWidth(count: count, room: 324) - expected) < 1e-9)
    }

    // MARK: What VoiceOver reads

    @Test func `the core bars read their count and range, and how many have no reading`() {
        #expect(CoreBars.spoken([0.06, 0.44, 0.2], formatter: formatter) == "3 cores, from 6% to 44%")
        #expect(CoreBars.spoken([0.5, nil], formatter: formatter) == "2 cores, from 50% to 50%, 1 with no reading")
        #expect(CoreBars.spoken([nil], formatter: formatter) == "1 core, 1 with no reading")
    }

    @Test func `the chart reads each series now and its highest point`() {
        let series = [
            ChartSeries(label: "User", metric: DropdownSamples.user, line: .solid),
            ChartSeries(label: "System", metric: DropdownSamples.system, line: .dashed),
        ]
        let spoken = VitalChart.spoken(series, window: DropdownSamples.cpu.window, formatter: formatter)
        // US English puts a narrow no-break space before "AM".
        #expect(spoken == "User, 17%, highest 43% at 9:14\u{202F}AM. System, 6%, highest 12% at 9:14\u{202F}AM.")
        let none = [ChartSeries(label: "User", metric: VitalsFixture.metric(.fraction, .empty), line: .solid)]
        #expect(VitalChart.spoken(none, window: VitalsFixture.window, formatter: formatter) == "User, not read yet.")
    }

    @Test func `a row reads its figure, then what its bar is a share of`() {
        #expect(DropdownText.rowSpoken("5%", share: "22%", of: .cpu) == "5%, 22% of CPU in use")
        #expect(DropdownText.rowSpoken("3.2 gigabytes", share: "22%", of: .memory)
            == "3.2 gigabytes, 22% of memory in use")
        #expect(DropdownText.rowSpoken("5%", share: nil, of: .cpu) == "5%")
        #expect(DropdownText.loadSpoken(["2.41", "2.18", "1.96"])
            == "2.41 over 1 minute, 2.18 over 5 minutes, 1.96 over 15 minutes")
        #expect(DropdownText.memoryBarSpoken(installed: "24 gigabytes", parts: ["app, 9.8 gigabytes"])
            == "Of 24 gigabytes: app, 9.8 gigabytes")
    }
}
