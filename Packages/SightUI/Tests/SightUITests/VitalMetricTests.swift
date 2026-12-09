// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What a metric shows now. Unknown is a state of its own, never a zero.
struct VitalMetricTests {
    typealias Fix = VitalsFixture

    private func state(_ availability: VitalAvailability, _ series: VitalSeries) -> VitalReadingState {
        VitalMetric(unit: .fraction, availability: availability, series: series).state(at: Fix.now)
    }

    @Test func `a source that has not answered has read nothing, whatever the series holds`() {
        #expect(state(.notAnsweredYet, .empty) == .notReadYet)
        #expect(state(.notAnsweredYet, Fix.flat(0.23)) == .notReadYet)
    }

    @Test(arguments: [nil, .notOnThisMac, .needsMoreAccess, .notSupportedBySystem] as [VitalUnavailableReason?])
    func `an unavailable source shows that with its reason, not its last value`(reason: VitalUnavailableReason?) {
        #expect(state(.unavailable(reason), Fix.flat(0.23)) == .unavailable(reason))
    }

    @Test func `an available source with no reading yet has read nothing`() {
        #expect(state(.available, .empty) == .notReadYet)
    }

    @Test func `the newest reading is the value now`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(0, 0.5), Fix.point(59, 0.23)])
        #expect(state(.available, series) == .value(0.23))
    }

    @Test func `inside a gap there is no reading, with the gap's reason`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(50, 0.23)], gaps: [Fix.gap(55, 60, .fellBehind)])
        #expect(state(.available, series) == .noReading(.fellBehind))
    }

    @Test func `a first read that failed is no reading, not "not read yet"`() {
        let series = VitalSeries(readInterval: nil, points: [], gaps: [Fix.gap(0, 1, .sourceFailed)])
        #expect(state(.available, series) == .noReading(.sourceFailed))
    }

    @Test func `a newest reading the source did not get is no reading`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(58, 0.23), Fix.unknown(59)])
        #expect(state(.available, series) == .noReading(nil))
    }

    @Test func `a newest reading the source cannot cover is unavailable`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.unknown(59, .notCovered)])
        #expect(state(.available, series) == .unavailable(nil), "no cause is given")
    }

    /// A source that stopped without a gap recorded: its value is current only while it is recent, the same limit
    /// as the line's hold (one read interval plus `VitalSeries.holdSlack`).
    @Test(arguments: [(25, true), (32, true), (32.5, false), (600, false)] as [(TimeInterval, Bool)])
    func `a value stands only while it is recent`(age: TimeInterval, current: Bool) {
        let series = VitalSeries(readInterval: 30, points: [Fix.point(60 - age, 0.4)])
        #expect(state(.available, series) == (current ? .value(0.4) : .noReading(nil)))
    }

    @Test func `without an interval there is no limit, and the newest value stands`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(-600, 0.4)])
        #expect(state(.available, series) == .value(0.4))
    }

    @Test func `a point dated after now is not the value now`() {
        let series = VitalSeries(readInterval: nil, points: [Fix.point(58, 0.23), Fix.point(65, 0.9)])
        #expect(state(.available, series) == .value(0.23))
        let onlyLater = VitalSeries(readInterval: nil, points: [Fix.point(65, 0.9)])
        #expect(state(.available, onlyLater) == .notReadYet)
    }

    @Test func `a reading after a gap ends it`() {
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(50, 0.4), Fix.point(58, 0.23)],
            gaps: [Fix.gap(52, 60)]
        )
        #expect(state(.available, series) == .value(0.23))
    }
}

/// The model travels as data: the app may hand it across a process boundary or keep it in a fixture.
struct VitalModelCodingTests {
    typealias Fix = VitalsFixture

    @Test func `a Glance model comes back the same through JSON`() throws {
        for model in [GlanceSamples.firstRun, GlanceSamples.states, GlanceSamples.desktop] {
            let data = try JSONEncoder().encode(model)
            #expect(try JSONDecoder().decode(GlanceVitalsModel.self, from: data) == model)
        }
    }

    @Test func `decoding keeps the rules of the initializers`() throws {
        let json = #"{"cpu": 9, "memory": -1, "network": 2, "agents": 4}"#
        let picture = try JSONDecoder().decode(MeterPicture.self, from: Data(json.utf8))
        #expect(picture.rows == [4, 0, 2, 4])
        let series = VitalSeries(
            readInterval: nil,
            points: [Fix.point(5, 1), Fix.point(1, 2)],
            gaps: [Fix.gap(9, 10), Fix.gap(2, 3)]
        )
        let decoded = try JSONDecoder().decode(VitalSeries.self, from: JSONEncoder().encode(series))
        #expect(decoded.points.map(\.time) == [Fix.at(1), Fix.at(5)])
        #expect(decoded.gaps.map(\.from) == [Fix.at(2), Fix.at(9)])
        let negative = #"{"readInterval": -5, "points": [], "gaps": []}"#
        #expect(try JSONDecoder().decode(VitalSeries.self, from: Data(negative.utf8)).readInterval == nil)
        let missing = #"{"points": [], "gaps": []}"#
        #expect(try JSONDecoder().decode(VitalSeries.self, from: Data(missing.utf8)).readInterval == nil)
        let slow = VitalSeries(readInterval: 30, points: [])
        #expect(try JSONDecoder().decode(VitalSeries.self, from: JSONEncoder().encode(slow)) == slow)
    }
}
