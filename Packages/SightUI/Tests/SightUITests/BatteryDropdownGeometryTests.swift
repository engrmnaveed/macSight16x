// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The battery dropdown laid out against the numbers of the frame A7e (`docs/design/handoff`) and of the dropdowns
/// before it.
///
/// From the frame: the content is 348 wide, as Glance's; the header is 56 with a 1 pt line under it; the chart is 72
/// tall beside a 30 pt column of axis labels, in the 126 pt section every dropdown shares; a row is 28 with its top
/// line inside it (`.tr`). Departures (views.md §6.9): without the range switch the chart's title row is 14, not 34;
/// each fact of the breakdown has a row of its own, where the frame sets two side by side; the frame's drawing and
/// cycles, its Bluetooth devices and its "Unplugged" mark are left out. Sizes the frame fixes are checked to half a
/// point; sizes text sets, to a point.
@MainActor
struct BatteryDropdownGeometryTests {
    private let formatter = VitalsFixture.formatter

    /// A dropdown drawn whole, as the previews draw it.
    private func rects(_ view: some View, scheme: ColorScheme = .light) -> [String: CGRect] {
        FrameCheck.rects(of: view.environment(\.dropdownHeightLimit, .infinity), scheme: scheme)
    }

    /// A dropdown at the fixtures' "now" with the sample's hour, top users and the given state and rows.
    private func model(
        state: BatteryDropdown.State,
        charge: VitalMetric = BatteryDropdownSamples.charge,
        toEmpty: Observed<TimeInterval> = .known(BatteryDropdownSamples.timeToEmpty),
        toFull: Observed<TimeInterval> = .known(BatteryDropdownSamples.timeToFull),
        capacity: VitalMetric? = nil,
        condition: BatteryDropdown.Condition? = nil
    ) -> BatteryDropdown {
        BatteryDropdown(
            charge: charge,
            state: state,
            timeToEmpty: toEmpty,
            timeToFull: toFull,
            maximumCapacity: capacity,
            condition: condition,
            topUsers: BatteryDropdownSamples.battery.topUsers,
            now: VitalsFixture.now
        )
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the battery dropdown matches A7e, region by region`(scheme: ColorScheme) {
        let rects = rects(BatteryPreviewContent.battery(), scheme: scheme)
        expectRect(rects, "header", left: 0, top: 0, width: 348, height: 56)
        expectRect(rects, "header.back", left: 8, top: 14, width: 28, height: 28)
        expectRect(rects, "header.title", left: 48, height: 20, tolerance: 1)
        expectRect(rects, "header.value", height: 26, right: 336, tolerance: 1)
        expectRect(rects, "middle", left: 0, top: 57, width: 348)
        // The chart: 8 + 14 + 8 + 72 + 2 + 14 + 8 = 126, as in A7a and A7b.
        expectRect(rects, "chart", left: 0, top: 57, width: 348, height: 126)
        expectRect(rects, "chart.title", left: 12, top: 65, height: 14, tolerance: 1)
        expectRect(rects, "chart.plot", left: 12, top: 87, width: 290, height: 72)
        expectRect(rects, "chart.axis", left: 12, top: 159, width: 324, height: 16, tolerance: 1)
        // The breakdown, under a line: three rows of 28, the first without a line of its own (A7e: `border-top: 0`).
        expectRect(rects, "breakdown", left: 0, top: 184, width: 348, height: 84)
        expectRect(rects, "breakdown.0", left: 0, top: 184, width: 348, height: 28)
        expectRect(rects, "breakdown.1", left: 0, top: 212, width: 348, height: 28)
        expectRect(rects, "breakdown.2", left: 0, top: 240, width: 348, height: 28)
        // The top users, under a line: a 26 pt heading, five rows of 28 with Xcode's open under it (three processes
        // and "2 more": four rows more), and what the list covers in two rows.
        expectRect(rects, "topUsers", left: 0, top: 269, width: 348, height: 334)
        expectRect(rects, "topUsers.coverage.0", left: 0, top: 547, width: 348, height: 28)
        expectRect(rects, "topUsers.coverage.1", left: 0, top: 575, width: 348, height: 28)
        #expect(rects["topUsers.coverage.2"] == nil, "every process has a figure in the sample")
        #expect(rects["topUsers.notInList"] == nil, "power has no figure for what the list leaves out")
        #expect(rects["footer"] == nil, "no footer without somewhere to go")
        #expect(FrameCheck.size(of: DropdownPreviewFrame(scheme: scheme) { BatteryPreviewContent.battery() })
            == CGSize(width: 348, height: 603))
    }

    /// One series: one key under the chart, as the frame's chart has one line, and no second.
    @Test func `the chart has one line and one key`() {
        let rects = rects(BatteryPreviewContent.battery())
        expectRect(rects, "chart.key.0", height: 14, tolerance: 1)
        #expect(rects["chart.key.1"] == nil)
        let start = rects["chart.start"]
        let legendRoom = rects["chart.legendRoom"]
        let now = rects["chart.now"]
        #expect(start != nil && legendRoom != nil && now != nil)
        if let start, let legendRoom, let now {
            #expect(start.maxX <= legendRoom.minX + 0.5 && legendRoom.maxX <= now.minX + 0.5, "nothing overlaps")
        }
    }

    // MARK: The rows each state has

    /// The breakdown has a row for each fact there is to say and nothing else: a state with no time, and a battery
    /// that publishes neither maximum capacity nor condition, has none, and no line for it either.
    @Test func `the breakdown has a row for each fact and no band where there is none`() {
        let capacity = BatteryDropdownSamples.maximumCapacity
        let facts: [(BatteryDropdown, Int)] = [
            (model(state: .onBattery), 1),
            (model(state: .charging), 1),
            (model(state: .full), 0),
            (model(state: .notCharging), 0),
            (model(state: .noReading), 0),
            (model(state: .full, capacity: capacity), 1),
            (model(state: .full, condition: .good), 1),
            (model(state: .full, capacity: capacity, condition: .good), 2),
            (model(state: .onBattery, capacity: capacity, condition: .good), 3),
            (model(state: .charging, capacity: capacity, condition: .good), 3),
        ]
        for (model, count) in facts {
            let rects = rects(BatteryDropdownView(model, onBack: {}))
            if count == 0 {
                #expect(rects["breakdown"] == nil, "\(model.state): no band")
                // The chart, a line, then the top users: a 26 pt heading, five rows and the two lines of coverage.
                expectRect(rects, "topUsers", top: 184, height: 222)
            } else {
                expectRect(rects, "breakdown", left: 0, top: 184, width: 348, height: CGFloat(28 * count))
                expectRect(rects, "topUsers", top: CGFloat(184 + 28 * count + 1))
                #expect(rects["breakdown.\(count)"] == nil)
            }
        }
    }

    /// A state without a value keeps its row, so nothing moves while a time is being estimated or a read is late.
    @Test func `a time still being estimated keeps its row`() {
        let drawn = { (empty: Observed<TimeInterval>) in
            rects(BatteryDropdownView(model(state: .onBattery, toEmpty: empty), onBack: {}))
        }
        let known = drawn(.known(BatteryDropdownSamples.timeToEmpty))
        let estimating = drawn(.unknown(.notReported))
        let wrong = drawn(.known(0))
        for other in [estimating, wrong] {
            expectRect(other, "breakdown.0", top: 184, height: 28)
            expectRect(other, "topUsers", top: 213)
            expectRect(other, "header", top: 0, height: 56)
        }
        #expect(known["breakdown.time.value"] != nil)
        #expect(estimating["breakdown.time.value"] != nil && wrong["breakdown.time.value"] != nil)
    }

    @Test func `the states take the same rows`() {
        let rects = rects(BatteryPreviewContent.states())
        expectRect(rects, "header.value", height: 26, tolerance: 1)
        expectRect(rects, "chart", top: 57, height: 126)
        // Until full ("No reading"), Maximum capacity (a block), Condition ("Check battery").
        expectRect(rects, "breakdown", top: 184, height: 84)
        for index in 0 ..< 3 {
            expectRect(rects, "breakdown.\(index)", height: 28)
        }
        let block = rects["breakdown.maximumCapacity.value"]
        #expect(block?.width == GlanceLayout.placeholderBlock.width, "a block where nothing has been read yet")
        // The top users before the first pass: a 26 pt heading and five skeleton rows of 28.
        expectRect(rects, "topUsers", top: 269, height: 166)
    }

    // MARK: Nothing overlaps

    /// The regions run down the dropdown in order, none inside another.
    @Test func `the regions stack without overlap`() throws {
        for content in [AnyView(BatteryPreviewContent.battery()), AnyView(BatteryPreviewContent.withFooter())] {
            let rects = rects(content)
            let names = ["header", "chart", "breakdown", "topUsers", "footer"].filter { rects[$0] != nil }
            #expect(names.count >= 4)
            for (above, below) in zip(names, names.dropFirst()) {
                let (first, second) = try (#require(rects[above]), #require(rects[below]))
                #expect(first.maxY <= second.minY + 0.5, "\(above) ends before \(below) starts")
            }
            for index in 0 ..< 2 {
                let first = try #require(rects["breakdown.\(index)"])
                let second = try #require(rects["breakdown.\(index + 1)"])
                #expect(first.maxY <= second.minY + 0.5, "rows \(index) and \(index + 1)")
            }
        }
    }

    /// In a row the label ends before the value starts, and the value ends inside the row's 12 pt of padding, for the
    /// widest words each row can hold.
    @Test func `a row's label and value never overlap`() throws {
        let capacity = BatteryDropdownSamples.maximumCapacity
        let wide: [(BatteryDropdown, BatteryDropdown.RowKind)] = [
            (model(state: .onBattery, toEmpty: .known(86340)), .time),
            (model(state: .charging, toFull: .known(86340)), .time),
            (model(state: .full, capacity: capacity), .maximumCapacity),
            (model(state: .full, condition: .permanentFailure), .condition),
            (model(state: .full, condition: .checkBattery), .condition),
        ]
        for (model, kind) in wide {
            let rects = rects(BatteryDropdownView(model, onBack: {}))
            let (row, label, value) = try (
                #require(rects["breakdown.0"]),
                #require(rects["breakdown.\(kind).label"]),
                #require(rects["breakdown.\(kind).value"])
            )
            #expect(label.maxX + SightSpacing.space3 <= value.minX + 0.5, "\(kind): a gap between label and value")
            #expect(value.maxX <= row.maxX - SightSpacing.space3 + 0.5, "\(kind): the value ends inside the padding")
            #expect(label.minX >= row.minX + SightSpacing.space3 - 0.5)
        }
    }

    // MARK: The header's second line

    /// A string's width in a type style (`caption` unless given), as it is drawn on one line.
    private func naturalWidth(_ text: String, _ style: TypeStyle = .caption) -> CGFloat {
        let probed = Text(verbatim: text).sightType(style).fixedSize().frameProbe("natural")
        return FrameCheck.rects(of: probed, width: 1000)["natural"]?.width ?? 0
    }

    /// The time and the capacity are numbers, in `data`; the condition is a word, in `bodyStrong`, the style memory's
    /// pressure word has (A7b).
    @Test func `the condition is a word in the pressure's style and the numbers are in data`() throws {
        let capacity = BatteryDropdownSamples.maximumCapacity
        let words: [(BatteryDropdown.Condition, String)] = [
            (.good, "Good"), (.fair, "Fair"), (.checkBattery, "Check battery"),
            (.permanentFailure, "Permanent failure"),
        ]
        for (condition, word) in words {
            let drawn = rects(BatteryDropdownView(model(state: .onBattery, capacity: capacity, condition: condition)))
            let value = try #require(drawn["breakdown.condition.value"])
            #expect(abs(value.width - naturalWidth(word, .bodyStrong)) <= 0.5, "\(word) is in bodyStrong")
            #expect(abs(value.width - naturalWidth(word, .data)) > 1, "\(word) is not in data")
            let time = try #require(drawn["breakdown.time.value"])
            #expect(abs(time.width - naturalWidth("5 h 12 min", .data)) <= 0.5, "the time is in data")
            let share = try #require(drawn["breakdown.maximumCapacity.value"])
            #expect(abs(share.width - naturalWidth("91%", .data)) <= 0.5, "the capacity is in data")
        }
    }

    /// The longest line each state can have, in the narrowest header (the back button leads it) with the widest charge,
    /// fits whole: it is never cut with an ellipsis, and ends before the charge begins.
    @Test(arguments: [ColorScheme.light, .dark])
    func `the longest second line of every state fits beside the charge`(scheme: ColorScheme) throws {
        let widest = 86340.0 // 23 h 59 min
        let full = flat(1)
        let cases: [BatteryDropdown] = [
            model(state: .onBattery, charge: full, toEmpty: .known(widest)),
            model(state: .charging, charge: full, toFull: .known(widest)),
            model(state: .full, charge: full),
            model(state: .notCharging, charge: full),
            model(state: .noReading, charge: full),
            model(state: .onBattery, charge: full, toEmpty: .known(19 * 86400)),
        ]
        for model in cases {
            let rects = rects(BatteryDropdownView(model, onBack: {}), scheme: scheme)
            let (detail, value, back) = try (
                #require(rects["header.detail"]), #require(rects["header.value"]), #require(rects["header.back"])
            )
            let text = try #require(model.detail(formatter)?.shown)
            #expect(abs(detail.width - naturalWidth(text)) <= 0.5, "\"\(text)\" is cut: \(detail.width) wide")
            #expect(detail.maxX + SightSpacing.space3 <= value.minX + 0.5, "\"\(text)\" ends before the charge")
            #expect(detail.minX >= back.maxX, "\"\(text)\" starts after the back button")
            #expect(value.maxX <= 348 - SightSpacing.space3 + 0.5, "the charge ends inside the padding")
        }
    }

    private func flat(_ value: Double) -> VitalMetric {
        let points = (0 ... 720).map { step in
            VitalPoint(time: VitalsFixture.now.addingTimeInterval(Double(step * 5 - 3600)), reading: .known(value))
        }
        let series = VitalSeries(readInterval: 5, points: points)
        return VitalMetric(unit: .fraction, availability: .available, series: series)
    }

    // MARK: Height

    /// Past 640 pt the middle scrolls between the header and the footer, which stay where they are (A4).
    @Test func `a tall dropdown stops at 640 and keeps its header and footer`() {
        let view = BatteryDropdownView(
            BatteryDropdownSamples.battery,
            open: BatteryDropdownSamples.open,
            onBack: {},
            onOpenSystem: {}
        )
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 640))
        let rects = FrameCheck.rects(of: view)
        expectRect(rects, "header", top: 0, height: 56)
        expectRect(rects, "middle", top: 57, height: 538)
        expectRect(rects, "footer", left: 0, top: 596, width: 348, height: 44)
        expectRect(rects, "footer.openSystem", top: 604, height: 28, right: 340, tolerance: 1)
    }

    /// A short dropdown is as tall as its content, with the footer's 45 only when it is given somewhere to go.
    @Test func `a short dropdown is its own height, with a footer only where it can open System`() {
        let view = BatteryDropdownView(BatteryDropdownSamples.battery)
        #expect(FrameCheck.size(of: view) == CGSize(width: 348, height: 491))
        let rects = FrameCheck.rects(of: view)
        #expect(rects["header.back"] == nil, "no back button without somewhere to go back to")
        #expect(rects["footer"] == nil)
        expectRect(rects, "header.title", left: 12, tolerance: 1)
        let withFooter = BatteryDropdownView(BatteryDropdownSamples.battery, onOpenSystem: {})
        #expect(FrameCheck.size(of: withFooter) == CGSize(width: 348, height: 536))
        expectRect(FrameCheck.rects(of: withFooter), "footer", left: 0, top: 492, width: 348, height: 44)
    }
}
