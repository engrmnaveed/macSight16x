// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What the Sensors panel draws and says, worked out without drawing (B16, F7; docs/decisions.md #42): the hottest
/// sensor and never the processor, the fans in the second line, a row only for what can be read, and no panel when
/// nothing can.
struct SystemSensorsTests {
    private typealias Samples = SystemSamples

    private let formatter = FixedRendering.formatter

    private func overview(_ sensors: SystemSensorsPanel?) -> SystemOverview {
        Samples.overview(sensors: sensors, gpu: nil)
    }

    private func model(_ panel: SystemSensorsPanel, _ formatter: SightFormatter? = nil) throws -> SystemPanelModel {
        try #require(SystemPanelModel.make(.sensors, in: overview(panel), formatter: formatter ?? self.formatter))
    }

    /// The names of the rows a depth shows, in order.
    private func names(_ model: SystemPanelModel, _ depth: Depth) -> [String] {
        rows(model).filter { depth >= $0.depth }.map(\.name)
    }

    private func rows(_ model: SystemPanelModel) -> [SystemPanelModel.Reading] {
        guard case let .rows(rows) = model.readings else { return [] }
        return rows
    }

    /// A panel with some of its temperatures out of reach.
    private func panel(
        hottest: VitalMetric = Samples.recent(.celsius, 58),
        ssd: VitalMetric = Samples.recent(.celsius, 41),
        battery: VitalMetric = Samples.recent(.celsius, 33),
        others: VitalMetric = Samples.recent(.celsius, 58),
        fans: SystemFans = .noFans,
        power: SystemPartPower? = nil
    ) -> SystemSensorsPanel {
        SystemSensorsPanel(
            hottest: SystemMetricLine(hottest),
            ssd: ssd,
            battery: battery,
            otherSensors: others,
            fans: fans,
            power: power
        )
    }

    private static let none = Samples.unavailable(.celsius)

    // MARK: The header

    @Test func `the value is the hottest sensor's, and the second line says so and gives the fastest fan`() throws {
        let model = try model(Samples.sensors())
        #expect(model.label == "Sensors")
        #expect(model.state == .normal)
        #expect(model.value?.shown == .text("58 °C"))
        #expect(model.detail == "hottest · fans 2,350 rpm")
        #expect(model.help == "The hottest of the sensors Sight can read.")
        #expect(model.headerSpoken == SpokenElement(
            label: "Sensors",
            value: "58 degrees Celsius, hottest sensor, fans 2,350 revolutions per minute"
        ))
        #expect(model.chartSpoken.label == "Sensors, last hour")
        #expect(model.chartSpoken.value.hasPrefix("58 degrees Celsius, highest "))
        #expect(model.lines.map(\.style) == [.neutral])
        #expect(model.scale == SparklineScale(top: 100))
        #expect(model.keys.isEmpty)
        #expect(model.users == nil)
        #expect(!model.opensDetail)
    }

    @Test func `a temperature is written in the system's unit`() throws {
        let american = SightFormatter(locale: Locale(identifier: "en_US"), calendar: .current, timeZone: .gmt)
        let model = try model(Samples.sensors(), american)
        #expect(model.value?.shown == .text("136 °F"))
        #expect(rows(model).first?.figure.shown == .text("106 °F"))
    }

    /// "Off" is said only of fans that are there and all stand still. Nothing is said while one is silent: it may be
    /// the fastest, or the one that turns.
    @Test func `the second line says of the fans only what is known of every one`() throws {
        let silent = VitalMetric(
            unit: .revolutions,
            availability: .available,
            series: VitalSeries(readInterval: 1, points: [
                VitalPoint(time: Samples.now.addingTimeInterval(-1), reading: .unknown(.notReported)),
            ])
        )
        let turning = Samples.recent(.revolutions, 2350)
        let still = Samples.recent(.revolutions, 0)
        let clauses: [(fans: SystemFans, shown: String?)] = [
            (Samples.fans(2330, 2350), "fans 2,350 rpm"),
            (Samples.fans(0, 2350), "fans 2,350 rpm"),
            (Samples.fans(0, 0), "fans off"),
            (Samples.fans(-0.0, -0.0), "fans off"),
            (Samples.fans(1450), "fan 1,450 rpm"),
            (Samples.fans(0), "fan off"),
            (.speeds([turning, silent]), nil),
            (.speeds([still, silent]), nil),
            (.speeds([still, Samples.unavailable(.revolutions)]), nil),
            (.speeds([still, Samples.recent(.revolutions, 90000)]), nil),
            (.speeds([]), nil),
            (.noFans, nil),
            (.notReported, nil),
            (.notReadYet, nil),
        ]
        for (fans, shown) in clauses {
            let model = try model(panel(fans: fans))
            let spoken = shown?.replacingOccurrences(of: "rpm", with: "revolutions per minute")
            #expect(model.detail == ["hottest", shown].compactMap(\.self).joined(separator: " · "), "\(fans)")
            #expect(
                model.headerSpoken.value
                    == ["58 degrees Celsius", "hottest sensor", spoken].compactMap(\.self).joined(separator: ", "),
                "\(fans)"
            )
        }
    }

    @Test func `a value that is not there is not called the hottest sensor's`() throws {
        let impossible = try model(panel(hottest: Samples.recent(.celsius, 400)))
        #expect(impossible.value?.shown == .invalid)
        #expect(impossible.detail == nil)
        #expect(impossible.help == nil)
        #expect(impossible.headerSpoken.value == "no valid reading")
        let waiting = VitalMetric(unit: .celsius, availability: .available, series: .empty)
        #expect(try model(panel(hottest: waiting)).detail == nil)
    }

    // MARK: The rows

    @Test func `the named parts come first, and the fans and the power from 4 times`() throws {
        let model = try model(Samples.sensors())
        #expect(names(model, .glance) == ["SSD", "Battery", "Other sensors"])
        let all = ["SSD", "Battery", "Other sensors", "Fan 1", "Fan 2", "Processor", "Memory", "Neural Engine"]
        #expect(names(model, .detail) == all)
        #expect(names(model, .inspect) == all)
        let figures = ["41 °C", "33 °C", "58 °C", "2,350 rpm", "2,330 rpm", "6.1 W", "1.2 W", "0 W"]
        #expect(rows(model).map(\.figure.shown) == figures.map(VitalReadout.Shown.text))
        #expect(Set(rows(model).map(\.id)).count == 8)
    }

    @Test func `a row reads its name and its figure, and a power how long it is an average over`() throws {
        let rows = try rows(model(Samples.sensors(fans: Samples.fans(2350, 0))))
        #expect(rows.map(\.spoken) == [
            SpokenElement(label: "SSD", value: "41 degrees Celsius"),
            SpokenElement(label: "Battery", value: "33 degrees Celsius"),
            SpokenElement(label: "Other sensors", value: "58 degrees Celsius"),
            SpokenElement(label: "Fan 1", value: "2,350 revolutions per minute"),
            SpokenElement(label: "Fan 2", value: "off"),
            SpokenElement(label: "Processor", value: "6.1 watts over 30 seconds"),
            SpokenElement(label: "Memory", value: "1.2 watts over 30 seconds"),
            SpokenElement(label: "Neural Engine", value: "0 watts over 30 seconds"),
        ])
        #expect(rows.map(\.caption) == [nil, nil, nil, nil, nil] + Array(repeating: "over 30 seconds", count: 3))
        #expect(rows[4].figure.shown == .text("Off"))
    }

    @Test func `a part that cannot be read has no row, whatever the cause, and the others stay`() throws {
        for reason in [nil, .notOnThisMac, .needsMoreAccess, .notSupportedBySystem] as [VitalUnavailableReason?] {
            let missing = Samples.unavailable(.celsius, reason)
            #expect(try names(model(panel(ssd: missing)), .glance) == ["Battery", "Other sensors"])
            #expect(try names(model(panel(battery: missing)), .glance) == ["SSD", "Other sensors"])
            #expect(try names(model(panel(others: missing)), .glance) == ["SSD", "Battery"])
        }
        let fans = SystemFans.speeds([Samples.unavailable(.revolutions), Samples.recent(.revolutions, 2330)])
        #expect(try names(model(panel(fans: fans)), .detail).last == "Fan 2", "a fan keeps its number")
        #expect(try names(model(panel(fans: Samples.fans(1450))), .detail).last == "Fan", "one fan needs no number")
        let power = SystemPartPower(
            averagedOver: 30,
            atMost: 30,
            processor: Samples.unavailable(.watts),
            memory: Samples.recent(.watts, 1.2),
            neuralEngine: Samples.unavailable(.watts)
        )
        #expect(try names(model(panel(power: power)), .detail) == ["SSD", "Battery", "Other sensors", "Memory"])
    }

    /// Before the first average there is a block, and no time is spoken of, drawn or read: nothing was read yet.
    @Test func `a power not read yet keeps its row, without a value or a time`() throws {
        let waiting = VitalMetric(unit: .watts, availability: .notAnsweredYet, series: .empty)
        let power = SystemPartPower(
            averagedOver: 5,
            atMost: 30,
            processor: waiting,
            memory: waiting,
            neuralEngine: waiting
        )
        let row = try #require(rows(model(panel(power: power))).last)
        #expect(row.figure.shown == .placeholderBlock)
        #expect(row.caption == nil)
        #expect(row.captionRoom == "over 30 seconds")
        #expect(row.spoken == SpokenElement(label: "Neural Engine", value: "not read yet"))
    }

    /// The words are the time read so far, and the room kept for them is the longest one's from the start.
    @Test func `a power says the time read so far`() throws {
        for (seconds, words) in [(5.0, "over 5 seconds"), (10, "over 10 seconds"), (30, "over 30 seconds")] {
            let row = try #require(rows(model(panel(power: Samples.partPower(over: seconds)))).last)
            #expect(row.caption == words)
            #expect(row.captionRoom == "over 30 seconds")
            #expect(row.spoken.value == "0 watts \(words)")
        }
    }

    // MARK: What cannot be read

    @Test func `the panel goes when no temperature and no fan can be read, and power does not keep it`() {
        func panels(_ panel: SystemSensorsPanel) -> Bool {
            overview(panel).panels.contains(.sensors)
        }
        for fans in [SystemFans.noFans, .notReported, .notReadYet, .speeds([Samples.unavailable(.revolutions)])] {
            let nothing = panel(
                hottest: Self.none, ssd: Self.none, battery: Self.none, others: Self.none,
                fans: fans, power: Samples.partPower
            )
            #expect(!panels(nothing), "\(fans)")
            #expect(panels(panel(fans: fans)), "\(fans)")
        }
        #expect(panels(panel(hottest: Self.none, battery: Self.none, others: Self.none)), "one part keeps it")
        #expect(!overview(nil).panels.contains(.sensors))
    }

    @Test func `with the fans alone there is no value and no chart, and they are still said`() throws {
        let fans = panel(
            hottest: Self.none, ssd: Self.none, battery: Self.none, others: Self.none, fans: Samples.fans(2350, 2330)
        )
        #expect(overview(fans).panels.contains(.sensors))
        let model = try model(fans)
        #expect(model.state == .normal)
        #expect(model.value == nil)
        #expect(model.detail == "fans 2,350 rpm")
        #expect(model.headerSpoken == SpokenElement(label: "Sensors", value: "fans 2,350 revolutions per minute"))
        #expect(model.lines.isEmpty)
        #expect(model.readingLine == nil)
        #expect(names(model, .glance).isEmpty)
        #expect(names(model, .detail) == ["Fan 1", "Fan 2"])
    }

    /// One sensor that falls silent takes the hottest with it; the parts that still answer stay.
    @Test func `without the hottest the parts stay, with no chart`() throws {
        let model = try model(panel(hottest: Self.none, others: Self.none))
        #expect(model.value == nil)
        #expect(model.detail == nil)
        #expect(model.lines.isEmpty)
        #expect(names(model, .glance) == ["SSD", "Battery"])
        #expect(model.headerSpoken == SpokenElement(label: "Sensors", value: ""))
    }

    @Test func `the fans that cannot be read are said, and a Mac without fans is not told that`() throws {
        #expect(try model(panel(fans: .notReported)).missingNote
            == "This Mac doesn't report fan speed. Temperatures still work.")
        for fans in [SystemFans.noFans, .notReadYet, Samples.fans(0, 0)] {
            #expect(try model(panel(fans: fans)).missingNote == nil, "\(fans)")
        }
    }

    @Test func `the sensors that have not answered are skeletons, not missing`() throws {
        let loading = SystemSamples.loading
        #expect(loading.panels.suffix(2) == [.sensors, .gpu])
        let model = try #require(SystemPanelModel.make(.sensors, in: loading, formatter: formatter))
        #expect(model.state == .loading)
        guard case .notRead = model.readings else {
            Issue.record("the sensors are listed before they were read")
            return
        }
        #expect(model.missingNote == nil)
        #expect(model.headerSpoken.value == "not read yet")
    }

    // MARK: Notes

    @Test func `the chart says that its figures are read only on screen, apart from a caption others share`() throws {
        let model = try model(Samples.sensors(.last7Days))
        #expect(model.readingLine == "Read only while on screen.")
        #expect(model.caption?.hasPrefix("Recorded since ") == true)
    }

    @Test func `the panels of undocumented figures are Sensors and GPU`() {
        let panels = SystemPanelModel.all(in: Samples.overview(), formatter: formatter)
        #expect(panels.filter(\.isUndocumented).map(\.id) == [.sensors, .gpu])
        #expect(SystemText.undocumentedParts
            == "Temperatures, fan speeds, power and GPU use come from parts of macOS that Apple doesn't document. "
            + "They may stop working after an update.")
    }

    /// Where the numbered sensors sit is not known, and a fan's key gives a number, not a side.
    @Test func `no word names a place the source does not know`() throws {
        let model = try model(Samples.sensors())
        let words = rows(model).flatMap { [$0.name, $0.spoken.label] }
            + [model.detail, model.help, model.headerSpoken.value, model.chartSpoken.value].compactMap(\.self)
        for word in words {
            for place in ["CPU", "GPU", "core", "die", "chip", "enclosure", "left", "right"] {
                #expect(!word.localizedCaseInsensitiveContains(place), "\(word)")
            }
        }
    }
}
