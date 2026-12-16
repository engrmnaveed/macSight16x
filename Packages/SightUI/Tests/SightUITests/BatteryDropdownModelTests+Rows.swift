// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The battery dropdown's rows under the chart (A7e): the time each state has, the maximum capacity and the condition
/// where the battery publishes them, a time that cannot be right, and a charge that cannot be right.
extension BatteryDropdownModelTests {
    private func labels(_ model: BatteryDropdown) -> [String] {
        model.rows(formatter).map(\.label)
    }

    // MARK: The time

    /// "Time left" while on battery and "Until full" while charging, each only in its own state.
    @Test func `the time row is named for its state and drawn only in it`() {
        #expect(labels(model(state: .onBattery)) == ["Time left"])
        #expect(labels(model(state: .charging)) == ["Until full"])
        for state in [BatteryDropdown.State.full, .notCharging, .noReading, .notReadYet, .unavailable(nil)] {
            #expect(labels(model(state: state)).isEmpty, "\(state) has no time to show")
        }
    }

    /// While macOS is still estimating, the time shows the no-reading look, never "0 min".
    @Test func `a time still being estimated shows no reading, never zero`() throws {
        for state in [BatteryDropdown.State.onBattery, .charging] {
            let result = model(state: state, toEmpty: .unknown(.notReported), toFull: .unknown(.notReported))
            let row = try #require(result.rows(formatter).first)
            #expect(row.readout.shown == .word("No reading"))
            #expect(row.readout.spoken == "no reading right now")
            #expect(!row.readout.hasValue)
        }
        let unavailable = model(state: .onBattery, toEmpty: .unknown(.notCovered))
        #expect(try #require(unavailable.rows(formatter).first).readout.shown == .word("Unavailable"))
    }

    @Test func `a time is written as a duration`() throws {
        let row = { (state: BatteryDropdown.State, seconds: TimeInterval) throws -> VitalReadout in
            let result = model(state: state, toEmpty: .known(seconds), toFull: .known(seconds))
            return try #require(result.rows(formatter).first).readout
        }
        #expect(try row(.onBattery, Self.fiveHoursTwelve).shown == .text("5 h 12 min"))
        #expect(try row(.charging, Self.fortyTwoMinutes).shown == .text("42 min"))
        #expect(try row(.onBattery, 90).shown == .text("1 min"), "whole units, never rounded up")
        #expect(try row(.onBattery, 45).shown == .text("45 seconds"))
        #expect(try row(.onBattery, 2 * 86400).shown == .text("2 days"))
    }

    /// Zero is what the system's dictionary says where a time does not apply, and a time below a second would read
    /// "0 seconds": neither is an estimate. A figure that cannot be right shows "—" and is never zero.
    @Test(arguments: [0, -1, 0.4, -0.0, Double.nan, .infinity, -.infinity, 1e300])
    func `a time that cannot be right is a dash, in the row and not in the header`(seconds: Double) throws {
        for state in [BatteryDropdown.State.onBattery, .charging] {
            let result = model(state: state, toEmpty: .known(seconds), toFull: .known(seconds))
            let row = try #require(result.rows(formatter).first)
            #expect(row.readout.shown == .invalid, "\(seconds) in \(state)")
            #expect(row.readout.spoken == "no valid reading")
            let detail = try #require(result.detail(formatter)).shown
            #expect(detail == (state == .onBattery ? "On battery" : "Charging"), "no time in the header")
        }
    }

    // MARK: Maximum capacity and condition

    /// A row whose metric is not covered is not drawn at all; one that is covered and not read yet has the
    /// not-read-yet look; one with a value shows it.
    @Test func `maximum capacity is drawn only where the battery publishes it`() throws {
        let rows = { (capacity: VitalMetric?) in
            model(state: .full, capacity: capacity).rows(formatter)
        }
        let missing = { (availability: VitalAvailability) in
            VitalMetric(unit: .fraction, availability: availability, series: .empty)
        }
        #expect(rows(nil).isEmpty, "not covered")
        #expect(rows(missing(.unavailable(.notOnThisMac))).isEmpty)
        #expect(rows(missing(.unavailable(nil))).isEmpty)
        #expect(rows(missing(.notAnsweredYet)).isEmpty, "the source has not said what it covers: nothing is drawn")
        let unread = try #require(rows(notRead).first)
        #expect(unread.label == "Maximum capacity")
        #expect(unread.readout.shown == .placeholderBlock)
        #expect(unread.readout.spoken == "not read yet")
        let read = try #require(rows(flat(0.91)).first)
        #expect(read.label == "Maximum capacity")
        #expect(read.readout.shown == .text("91%"))
        #expect(read.readout.spoken == "91%")
        let wrong = try #require(rows(flat(1.4)).first)
        #expect(wrong.readout.shown == .invalid, "a share above 100% cannot be right")
    }

    struct Word: Sendable {
        let condition: BatteryDropdown.Condition
        let shown: VitalReadout.Shown
        let spoken: String

        init(_ condition: BatteryDropdown.Condition, _ shown: VitalReadout.Shown, _ spoken: String) {
            self.condition = condition
            self.shown = shown
            self.spoken = spoken
        }
    }

    /// The condition's words follow the system's `BatteryHealth` (good, fair, poor, check battery, permanent failure);
    /// before the first read it is not read yet, and a failed read says so.
    @Test(arguments: [
        Word(.good, .text("Good"), "Good"),
        Word(.fair, .text("Fair"), "Fair"),
        Word(.poor, .text("Poor"), "Poor"),
        Word(.checkBattery, .text("Check battery"), "Check battery"),
        Word(.permanentFailure, .text("Permanent failure"), "Permanent failure"),
        Word(.notReadYet, .placeholderBlock, "not read yet"),
        Word(.noReading, .word("No reading"), "no reading right now"),
    ])
    func `the condition has a word for each of its states`(case word: Word) throws {
        let present = try #require(model(state: .full, condition: word.condition).rows(formatter).first)
        #expect(present.label == "Condition")
        #expect(present.readout.shown == word.shown)
        #expect(present.readout.spoken == word.spoken)
        #expect(labels(model(state: .full, condition: nil)).isEmpty, "not covered: no row, no placeholder")
    }

    @Test func `the rows come in one fixed order`() {
        let all = model(state: .onBattery, capacity: flat(0.91), condition: .good)
        #expect(labels(all) == ["Time left", "Maximum capacity", "Condition"])
        let charging = model(state: .charging, capacity: flat(0.91), condition: .good)
        #expect(labels(charging) == ["Until full", "Maximum capacity", "Condition"])
        let full = model(state: .full, capacity: flat(0.91), condition: .good)
        #expect(labels(full) == ["Maximum capacity", "Condition"])
        #expect(labels(model(state: .onBattery, condition: .fair)) == ["Time left", "Condition"])
    }

    // MARK: A charge that cannot be right

    /// A charge below 0, above 100% or not a number shows "—" and is read "no valid reading". It is never clamped to
    /// a number the person would believe.
    @Test(arguments: [-0.01, -1, 1.01, 2, Double.nan, .infinity, -.infinity])
    func `a charge that cannot be right shows a dash and is never clamped`(charge: Double) {
        let result = model(charge: flat(charge), state: .onBattery)
        let readout = result.chargeReadout(formatter)
        #expect(readout.shown == .invalid, "\(charge)")
        #expect(readout.spoken == "no valid reading")
        #expect(result.detail(formatter)?.shown == "On battery · 5 h 12 min left", "the rest is unchanged")
    }

    @Test(arguments: [(0.0, "0%"), (0.004, "<1%"), (0.78, "78%"), (1.0, "100%"), (1.0 + 1e-12, "100%")])
    func `a charge that can be right is written whole`(charge: Double, shown: String) {
        #expect(model(charge: flat(charge), state: .onBattery).chargeReadout(formatter).shown == .text(shown))
    }

    @Test func `a charge not read yet, unavailable or without a reading keeps its own look`() {
        let notAnswered = VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: .empty)
        #expect(model(charge: notAnswered, state: .notReadYet).chargeReadout(formatter).shown == .placeholderBlock)
        let none = VitalMetric(unit: .fraction, availability: .unavailable(.notOnThisMac), series: .empty)
        let absent = model(charge: none, state: .unavailable(.notOnThisMac)).chargeReadout(formatter)
        #expect(absent.shown == .word("Unavailable"))
        #expect(absent.spoken == "not available on this Mac")
        let gap = VitalsFixture.metric(.fraction, VitalSeries(
            readInterval: 1,
            points: [VitalsFixture.point(50, 0.78)],
            gaps: [VitalsFixture.gap(55, 60)]
        ))
        #expect(model(charge: gap, state: .noReading).chargeReadout(formatter).shown == .word("No reading"))
    }
}
