// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// The battery dropdown's input (A7e): what its initializer keeps and drops, how it decodes, the chart's fixed scale
/// and the words of each state in the header. The rows each state has, a time or a charge that cannot be right, are in
/// `BatteryDropdownModelTests+Rows`; what VoiceOver reads is in `BatteryDropdownSpokenTests` and where each part is
/// laid out in `BatteryDropdownGeometryTests`.
@MainActor
struct BatteryDropdownModelTests {
    let formatter = VitalsFixture.formatter

    /// 5 h 12 min and 42 min, in seconds: the copy guide's sample time left, and a time to full.
    nonisolated static let fiveHoursTwelve: TimeInterval = 18720
    nonisolated static let fortyTwoMinutes: TimeInterval = 2520

    /// A battery dropdown at the fixtures' "now", with the sample's charge and top users unless given.
    func model(
        charge: VitalMetric = BatteryDropdownSamples.charge,
        state: BatteryDropdown.State,
        toEmpty: Observed<TimeInterval> = .known(fiveHoursTwelve),
        toFull: Observed<TimeInterval> = .known(fortyTwoMinutes),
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

    func flat(_ value: Double) -> VitalMetric {
        VitalsFixture.metric(.fraction, VitalsFixture.flat(value))
    }

    /// A share that can be read, but has not been yet.
    let notRead = VitalMetric(unit: .fraction, availability: .available, series: .empty)

    // MARK: Samples and coding

    @Test func `the samples survive coding unchanged`() throws {
        for sample in [BatteryDropdownSamples.battery, BatteryDropdownSamples.states] {
            let decoded = try JSONDecoder().decode(BatteryDropdown.self, from: JSONEncoder().encode(sample))
            #expect(decoded == sample)
        }
    }

    @Test func `the chart shows the hour before now`() {
        let sample = BatteryDropdownSamples.battery
        #expect(sample.window.end == BatteryDropdownSamples.now)
        #expect(sample.window.duration == 3600)
        #expect(sample.span == .lastHour)
    }

    /// The sample is the copy guide's: 78%, on battery, 5 h 12 min.
    @Test func `the main sample is the copy guide's battery`() {
        let sample = BatteryDropdownSamples.battery
        #expect(sample.chargeReadout(formatter).shown == .text("78%"))
        #expect(sample.state == .onBattery)
        #expect(sample.detail(formatter)?.shown == "On battery · 5 h 12 min left")
    }

    // MARK: What the initializer keeps

    struct Times: Sendable {
        let state: BatteryDropdown.State
        /// The time the dropdown keeps for the state given both, or `nil` for none.
        let kept: Observed<TimeInterval>?
    }

    /// Only two states have a time: the time to empty while on battery, the time to full while charging. In every
    /// other state, a time handed over is not kept, so it is never drawn or read.
    @Test(arguments: [
        Times(state: .onBattery, kept: .known(fiveHoursTwelve)),
        Times(state: .charging, kept: .known(fortyTwoMinutes)),
        Times(state: .full, kept: nil),
        Times(state: .notCharging, kept: nil),
        Times(state: .noReading, kept: nil),
        Times(state: .notReadYet, kept: nil),
        Times(state: .unavailable(nil), kept: nil),
        Times(state: .unavailable(.notOnThisMac), kept: nil),
    ])
    func `a time is kept only in the state where it is valid`(case row: Times) {
        let result = model(state: row.state)
        #expect(result.time == row.kept)
    }

    /// The dropdown picks the time for the state itself: the other time, which the feed may also hold, never stands in.
    @Test func `the time of the other state never stands in`() {
        let onBattery = model(state: .onBattery, toEmpty: .unknown(.notReported))
        #expect(onBattery.time == .unknown(.notReported), "the time to full is not the time left")
        let charging = model(state: .charging, toFull: .unknown(.notReported))
        #expect(charging.time == .unknown(.notReported), "the time to empty is not the time to full")
    }

    @Test func `the charge is always read as a share, on the chart's fixed scale`() {
        let bytes = VitalMetric(unit: .bytes, availability: .available, series: VitalsFixture.flat(5))
        #expect(model(charge: bytes, state: .onBattery).charge.unit == .fraction)
        let window = BatteryDropdownSamples.battery.window
        for peak in [0.0, 0.1, 0.4, 0.95, 1.0] {
            let drawn = model(charge: flat(peak), state: .onBattery)
            #expect(SparklineScale.chart(by: [drawn.charge], in: window) == .fraction, "a peak of \(peak)")
        }
        // The data may be anything: the scale is still 0 to 100%.
        #expect(SparklineScale.chart(by: [BatteryDropdownSamples.charge], in: window).top == 1)
        #expect(SparklineScale.chart(by: [BatteryDropdownSamples.chargingCharge], in: window).top == 1)
    }

    // MARK: Decoding keeps the rules

    /// The model as JSON, with one key replaced, decoded again.
    func decoded(
        _ base: BatteryDropdown,
        replacing key: String,
        with value: some Encodable,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> BatteryDropdown {
        var object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any],
            sourceLocation: sourceLocation
        )
        object[key] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(value))
        return try JSONDecoder().decode(
            BatteryDropdown.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
    }

    @Test func `decoding drops a time that is not valid in the state`() throws {
        let charging = model(state: .charging)
        #expect(charging.time == .known(Self.fortyTwoMinutes))
        for state in [BatteryDropdown.State.full, .notCharging, .noReading, .notReadYet, .unavailable(nil)] {
            let decoded = try decoded(charging, replacing: "state", with: state)
            #expect(decoded.state == state)
            #expect(decoded.time == nil, "\(state) has no time")
        }
        // The other way: a state that has a time and none given has no estimate yet, never zero.
        let full = model(state: .full)
        #expect(full.time == nil)
        #expect(try decoded(full, replacing: "state", with: BatteryDropdown.State.onBattery).time
            == .unknown(.notReported))
    }

    @Test func `decoding reads a charge and a maximum capacity as shares, and drops what is not covered`() throws {
        let base = model(state: .onBattery, capacity: flat(0.91), condition: .good)
        let bytes = VitalMetric(unit: .bytes, availability: .available, series: VitalsFixture.flat(5))
        #expect(try decoded(base, replacing: "charge", with: bytes).charge.unit == .fraction)
        #expect(try decoded(base, replacing: "maximumCapacity", with: bytes).maximumCapacity?.unit == .fraction)
        for availability in [VitalAvailability.notAnsweredYet, .unavailable(nil), .unavailable(.notOnThisMac)] {
            let metric = VitalMetric(unit: .fraction, availability: availability, series: VitalsFixture.flat(0.91))
            #expect(try decoded(base, replacing: "maximumCapacity", with: metric).maximumCapacity == nil)
        }
    }

    // MARK: The header's second line: every state's words

    struct Line: Sendable {
        let state: BatteryDropdown.State
        let time: Observed<TimeInterval>
        let shown: String?
        let spoken: String?

        init(_ state: BatteryDropdown.State, _ time: Observed<TimeInterval>, _ shown: String?, _ spoken: String?) {
            self.state = state
            self.time = time
            self.shown = shown
            self.spoken = spoken
        }
    }

    /// The state's word, with its time where one is valid. A time that macOS is still estimating is left out; the row
    /// under the chart says "No reading".
    @Test(arguments: [
        Line(.onBattery, .known(fiveHoursTwelve), "On battery · 5 h 12 min left", "On battery, 5 h 12 min left"),
        Line(.onBattery, .unknown(.notReported), "On battery", "On battery"),
        Line(.onBattery, .unknown(.notCovered), "On battery", "On battery"),
        Line(.onBattery, .known(0), "On battery", "On battery"),
        Line(.charging, .known(fortyTwoMinutes), "Charging · 42 min until full", "Charging, 42 min until full"),
        Line(.charging, .known(3600), "Charging · 1 h until full", "Charging, 1 h until full"),
        Line(.charging, .unknown(.notReported), "Charging", "Charging"),
        Line(.full, .known(fortyTwoMinutes), "Fully charged", "Fully charged"),
        Line(.full, .unknown(.notReported), "Fully charged", "Fully charged"),
        Line(.notCharging, .known(fortyTwoMinutes), "Connected, not charging", "Connected, not charging"),
        Line(.notCharging, .unknown(.notReported), "Connected, not charging", "Connected, not charging"),
        Line(.noReading, .known(fortyTwoMinutes), "State not reported", "State not reported"),
        Line(.noReading, .unknown(.notReported), "State not reported", "State not reported"),
        Line(.notReadYet, .known(fortyTwoMinutes), nil, nil),
        Line(.unavailable(.notOnThisMac), .known(fortyTwoMinutes), nil, nil),
        Line(.unavailable(nil), .unknown(.notReported), nil, nil),
    ])
    func `every state has its words, and a time only where one is valid`(case line: Line) {
        let result = model(state: line.state, toEmpty: line.time, toFull: line.time)
        let detail = result.detail(formatter)
        #expect(detail?.shown == line.shown)
        #expect(detail?.spoken == line.spoken)
    }
}
