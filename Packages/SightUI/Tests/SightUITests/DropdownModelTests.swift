// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The dropdowns' inputs (A7a, A7b): the list's limits and coding, the chart's scale, the new units and what
/// VoiceOver reads for the parts that are one element.
@MainActor
struct DropdownModelTests {
    private let formatter = VitalsFixture.formatter
    private nonisolated static let gigabyte = 1_073_741_824.0

    private func row(_ pid: Int32, figure: Double, members: Int = 0, more: Int = 0) -> ProcessList.Row {
        ProcessList.Row(
            id: .process(ProcessKey(pid: pid, startMicroseconds: 1)),
            name: .known(ObservedString("p\(pid)")),
            figure: figure,
            members: (0 ..< members).map {
                ProcessList.Member(
                    id: ProcessKey(pid: 1000 + Int32($0), startMicroseconds: 1),
                    name: .unknown(.notReported),
                    figure: .unknown(.notReported)
                )
            },
            moreMembers: more
        )
    }

    // MARK: The list

    /// Top five (VIT-1, VIT-2), up to four processes under a row, and the rest counted; no count below zero.
    @Test func `a list keeps five rows and four processes a row, and counts the rest`() {
        let list = ProcessList(
            measure: .cpu,
            rows: (1 ... 7).map { row(Int32($0), figure: 0.1, members: $0 == 1 ? 6 : 0, more: $0 == 1 ? 3 : 0) },
            scope: .yourProcesses,
            notReadable: -4,
            unranked: -1,
            notInList: nil
        )
        #expect(list.rows.count == 5)
        #expect(list.rows[0].members.count == 4)
        #expect(list.rows[0].moreMembers == 5)
        #expect(list.rows[0].canOpen)
        #expect(!list.rows[1].canOpen, "a lone process has nothing to open")
        #expect(list.notReadable == 0)
        #expect(list.unranked == 0)
    }

    @Test func `decoding a list keeps the initializer's rules`() throws {
        let list = ProcessList(
            measure: .memory,
            rows: [row(1, figure: 5, members: 2)],
            scope: .yourProcesses,
            notReadable: 3,
            unranked: 1,
            notInList: nil
        )
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(list)) as? [String: Any])
        var rows = try #require(object["rows"] as? [[String: Any]])
        rows = Array(repeating: rows[0], count: 8)
        rows[0]["members"] = Array(repeating: (rows[0]["members"] as? [Any])?.first as Any, count: 9)
        object["rows"] = rows
        object["notReadable"] = -2
        let decoded = try JSONDecoder().decode(ProcessList.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(decoded.rows.count == 5)
        #expect(decoded.rows[0].members.count == 4)
        #expect(decoded.rows[0].moreMembers == 5)
        #expect(decoded.notReadable == 0)
    }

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

    /// A value, the base of its unit if any, and the top it rounds up to.
    struct Rounding: Sendable {
        let value: Double
        let base: Double?
        let top: Double
    }

    /// A share stays 0 to 100 percent (views.md §2); other units round their peak up to 1, 2 or 5 times a power of
    /// ten in the unit they are written in, never below the rate floor.
    @Test(arguments: [
        Rounding(value: 9.8 * gigabyte, base: 1024, top: 10 * gigabyte),
        Rounding(value: 10 * gigabyte, base: 1024, top: 10 * gigabyte), // already round
        Rounding(value: 4_200_000, base: 1000, top: 5_000_000),
        Rounding(value: 999_000, base: 1000, top: 1_000_000),
        Rounding(value: 310_000, base: 1000, top: 500_000),
        Rounding(value: 100_000, base: 1024, top: 102_400), // the floor, in memory's units
        Rounding(value: 2.41, base: nil, top: 5),
        Rounding(value: 0.7, base: nil, top: 1),
        Rounding(value: 0, base: 1000, top: 1),
        Rounding(value: .nan, base: 1000, top: 1),
    ])
    func `values round up to a round top`(rounding: Rounding) {
        let top = SparklineScale.roundedUp(rounding.value, base: rounding.base)
        #expect(abs(top - rounding.top) <= rounding.top * 1e-12, "\(rounding.value) rounds up to \(top)")
    }

    @Test func `a chart's scale is fixed for shares and rounded up for sizes`() {
        let window = DropdownSamples.memory.window
        #expect(SparklineScale.chart(by: [DropdownSamples.user], in: window) == .fraction)
        let memory = DropdownSamples.memory
        let scale = SparklineScale.chart(by: [memory.app, memory.wired, memory.compressed], in: window)
        #expect(scale.top == 10 * Self.gigabyte, "the app line peaks at 9.8 GB")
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

    // MARK: Bars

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
