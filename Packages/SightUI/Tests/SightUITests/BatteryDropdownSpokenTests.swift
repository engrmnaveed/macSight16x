// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for the battery dropdown, pinned word for word for every state (copy guide §5). The header,
/// the chart and the top users are the shared pieces, handed this dropdown's words; each row is this dropdown's own.
/// Whether the view attaches each one is checked in the accessibility pass (M1-17).
@MainActor
struct BatteryDropdownSpokenTests {
    private let formatter = VitalsFixture.formatter

    private func flat(_ value: Double) -> VitalMetric {
        VitalsFixture.metric(.fraction, VitalsFixture.flat(value))
    }

    /// A dropdown at the fixtures' "now": the given charge, state and times, and the sample's top users.
    private func model(
        charge: Double = 0.78,
        state: BatteryDropdown.State,
        toEmpty: Observed<TimeInterval> = .known(18720),
        toFull: Observed<TimeInterval> = .known(2520),
        capacity: VitalMetric? = nil,
        condition: BatteryDropdown.Condition? = nil
    ) -> BatteryDropdown {
        BatteryDropdown(
            charge: flat(charge),
            state: state,
            timeToEmpty: toEmpty,
            timeToFull: toFull,
            maximumCapacity: capacity,
            condition: condition,
            topUsers: BatteryDropdownSamples.battery.topUsers,
            now: VitalsFixture.now
        )
    }

    private func header(_ model: BatteryDropdown) -> SpokenElement {
        DropdownSpoken.header(
            VitalsText.battery,
            readout: model.chargeReadout(formatter),
            detail: model.detail(formatter)
        )
    }

    // MARK: Header

    struct Heading: Sendable {
        let charge: Double
        let state: BatteryDropdown.State
        let toEmpty: Observed<TimeInterval>
        let toFull: Observed<TimeInterval>
        let value: String

        /// A charge and a state, the time to empty and the time to full the feed holds, and what is read.
        init(
            _ charge: Double,
            _ state: BatteryDropdown.State,
            _ toEmpty: Observed<TimeInterval>,
            _ toFull: Observed<TimeInterval>,
            _ value: String
        ) {
            self.charge = charge
            self.state = state
            self.toEmpty = toEmpty
            self.toFull = toFull
            self.value = value
        }
    }

    /// One heading: the name, then the charge and the state with its time where one is valid. A time that macOS is
    /// still estimating is left out of the header, and a state the system did not give is said so.
    @Test(arguments: [
        Heading(0.78, .onBattery, .known(18720), .unknown(.notReported), "78%, On battery, 5 h 12 min left"),
        Heading(0.78, .onBattery, .unknown(.notReported), .known(2520), "78%, On battery"),
        Heading(0.41, .charging, .unknown(.notReported), .known(2520), "41%, Charging, 42 min until full"),
        Heading(0.41, .charging, .known(18720), .unknown(.notReported), "41%, Charging"),
        Heading(1, .full, .known(18720), .known(2520), "100%, Fully charged"),
        Heading(0.8, .notCharging, .known(18720), .known(2520), "80%, Connected, not charging"),
        Heading(0.78, .noReading, .known(18720), .known(2520), "78%, State not reported"),
        Heading(0.78, .onBattery, .known(0), .unknown(.notReported), "78%, On battery"),
        Heading(1.2, .onBattery, .known(18720), .known(2520), "no valid reading, On battery, 5 h 12 min left"),
    ])
    func `the header reads the charge, then the state with its time`(case heading: Heading) {
        let spoken = header(model(
            charge: heading.charge,
            state: heading.state,
            toEmpty: heading.toEmpty,
            toFull: heading.toFull
        ))
        #expect(spoken == SpokenElement(label: "Battery", value: heading.value))
    }

    /// Before the first read, or where the battery cannot be read, the header says only that.
    @Test func `the header reads the state of a battery that has not been read or cannot be`() {
        let notAnswered = VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: .empty)
        let first = BatteryDropdown(
            charge: notAnswered,
            state: .notReadYet,
            topUsers: .unknown(.notReported),
            now: VitalsFixture.now
        )
        #expect(header(first) == SpokenElement(label: "Battery", value: "not read yet"))
        let none = VitalMetric(unit: .fraction, availability: .unavailable(.notOnThisMac), series: .empty)
        let absent = BatteryDropdown(
            charge: none,
            state: .unavailable(.notOnThisMac),
            topUsers: .unknown(.notCovered),
            now: VitalsFixture.now
        )
        #expect(header(absent) == SpokenElement(label: "Battery", value: "not available on this Mac"))
    }

    // MARK: The rows

    @Test func `each row reads its label, then its value`() {
        let spoken = { (model: BatteryDropdown) in model.rows(formatter).map(BatteryDropdownSpoken.row) }
        let full = model(state: .onBattery, capacity: flat(0.91), condition: .good)
        #expect(spoken(full) == [
            SpokenElement(label: "Time left", value: "5 h 12 min"),
            SpokenElement(label: "Maximum capacity", value: "91%"),
            SpokenElement(label: "Condition", value: "Good"),
        ])
        #expect(spoken(model(state: .charging)) == [SpokenElement(label: "Until full", value: "42 min")])
    }

    /// A value that is not read yet, has no reading or cannot be right reads as every vital does (copy guide §5).
    @Test func `a row without a value says why, in the words of every vital`() {
        let spoken = { (model: BatteryDropdown) in model.rows(formatter).map(BatteryDropdownSpoken.row) }
        let unread = VitalMetric(unit: .fraction, availability: .available, series: .empty)
        let estimating = model(
            state: .charging,
            toFull: .unknown(.notReported),
            capacity: unread,
            condition: .notReadYet
        )
        #expect(spoken(estimating) == [
            SpokenElement(label: "Until full", value: "no reading right now"),
            SpokenElement(label: "Maximum capacity", value: "not read yet"),
            SpokenElement(label: "Condition", value: "not read yet"),
        ])
        let wrong = model(state: .onBattery, toEmpty: .known(-5), capacity: flat(1.5), condition: .noReading)
        #expect(spoken(wrong) == [
            SpokenElement(label: "Time left", value: "no valid reading"),
            SpokenElement(label: "Maximum capacity", value: "no valid reading"),
            SpokenElement(label: "Condition", value: "no reading right now"),
        ])
        let unavailable = model(state: .onBattery, toEmpty: .unknown(.notCovered))
        #expect(spoken(unavailable) == [SpokenElement(label: "Time left", value: "not available")])
    }

    @Test(arguments: [
        (BatteryDropdown.Condition.good, "Good"), (.fair, "Fair"), (.poor, "Poor"),
        (.checkBattery, "Check battery"), (.permanentFailure, "Permanent failure"),
    ])
    func `the condition is read as it is shown`(condition: BatteryDropdown.Condition, word: String) throws {
        let row = try #require(model(state: .full, condition: condition).rows(formatter).first)
        #expect(BatteryDropdownSpoken.row(row) == SpokenElement(label: "Condition", value: word))
        #expect(row.readout.shown == .text(word))
    }

    // MARK: The chart and the top users

    /// The chart reads its one line: the charge now and its highest point in the hour.
    @Test func `the chart reads the charge now and its highest point`() {
        let sample = BatteryDropdownSamples.battery
        let series = [ChartSeries(label: BatteryDropdownText.charge, metric: sample.charge, line: .solid)]
        // US English puts a narrow no-break space before "AM".
        #expect(VitalChart.spoken(series, window: sample.window, formatter: formatter)
            == "Charge, 78%, highest 94% at 9:02\u{202F}AM.")
        #expect(DropdownText.chart(VitalsText.battery, span: sample.span) == "Battery, last hour")
    }

    /// The list says "power", in watts, and has no bar: each row reads its figure alone. Never "energy".
    @Test func `the top users read in watts, with no share`() {
        guard case let .known(list) = BatteryDropdownSamples.battery.topUsers else {
            Issue.record("the sample has top users")
            return
        }
        #expect(list.measure == .power)
        let read = { (index: Int) in
            DropdownSpoken.row(list.rows[index], measure: .power, whole: 9, formatter: formatter)
        }
        #expect(read(0) == SpokenElement(label: "Xcode", value: "3.4 watts"))
        #expect(read(1) == SpokenElement(label: "Safari", value: "1.1 watts"))
        #expect(read(4) == SpokenElement(label: "node", value: "less than 0.1 watts"))
        #expect(DropdownSpoken.coverage(list, formatter: formatter) == [
            SpokenElement(label: "Covers", value: "Your processes"),
            SpokenElement(label: "Could not be read", value: "214"),
        ], "no \"Not in this list\" for power")
        #expect(DropdownText.detail(of: .power) == "by app · power")
    }

    // MARK: Words

    /// Decision #58: power, in watts. Never Activity Monitor's "energy impact", and no "Using the most energy".
    @Test func `no word of the dropdown says energy`() {
        let words = [
            BatteryDropdownText.charge, BatteryDropdownText.onBattery, BatteryDropdownText.charging,
            BatteryDropdownText.full, BatteryDropdownText.notCharging, BatteryDropdownText.notReported,
            BatteryDropdownText.timeLeftLabel, BatteryDropdownText.untilFullLabel,
            BatteryDropdownText.maximumCapacity, BatteryDropdownText.condition, BatteryDropdownText.good,
            BatteryDropdownText.fair, BatteryDropdownText.poor, BatteryDropdownText.checkBattery,
            BatteryDropdownText.permanentFailure, BatteryDropdownText.timeLeft("5 h"),
            BatteryDropdownText.untilFull("5 h"), DropdownText.detail(of: .power), DropdownText.topUsers,
        ]
        for word in words {
            #expect(!word.localizedCaseInsensitiveContains("energy"), "\(word)")
            #expect(!word.localizedCaseInsensitiveContains("impact"), "\(word)")
        }
    }

    /// The patterns the header is built from.
    @Test func `the patterns read as the copy guide and the system panel write them`() {
        #expect(BatteryDropdownText.timeLeft("5 h 12 min") == "5 h 12 min left")
        #expect(BatteryDropdownText.untilFull("42 min") == "42 min until full")
        #expect(BatteryDropdownText.stateWithTime("On battery", "5 h 12 min left") == "On battery · 5 h 12 min left")
        #expect(SystemText.timeLeft("5 h 12 min") == BatteryDropdownText.timeLeft("5 h 12 min"), "as B16 says it")
        #expect(SystemText.untilFull("42 min") == BatteryDropdownText.untilFull("42 min"), "as B16 says it")
    }
}
