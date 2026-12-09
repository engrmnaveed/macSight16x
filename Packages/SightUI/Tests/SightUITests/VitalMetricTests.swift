// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightUI
import Testing

/// What a metric shows now. Unknown is a state of its own, never a zero.
struct VitalMetricTests {
    typealias Fix = VitalsFixture

    private func state(_ availability: VitalAvailability, _ series: VitalSeries) -> VitalReadingState {
        VitalMetric(unit: .fraction, availability: availability, series: series).state
    }

    @Test func `a source that has not answered has read nothing, whatever the series holds`() {
        #expect(state(.notAnsweredYet, .empty) == .notReadYet)
        #expect(state(.notAnsweredYet, Fix.flat(0.23)) == .notReadYet)
    }

    @Test func `an unavailable source shows that, not its last value`() {
        #expect(state(.unavailable, Fix.flat(0.23)) == .unavailable)
    }

    @Test func `an available source with no reading yet has read nothing`() {
        #expect(state(.available, .empty) == .notReadYet)
    }

    @Test func `the newest reading is the value now`() {
        let series = VitalSeries(points: [Fix.point(0, 0.5), Fix.point(59, 0.23)])
        #expect(state(.available, series) == .value(0.23))
    }

    @Test func `inside a gap there is no reading, with the gap's reason`() {
        let series = VitalSeries(points: [Fix.point(50, 0.23)], gaps: [Fix.gap(55, 60, .fellBehind)])
        #expect(state(.available, series) == .noReading(.fellBehind))
    }

    @Test func `a first read that failed is no reading, not "not read yet"`() {
        let series = VitalSeries(points: [], gaps: [Fix.gap(0, 1, .sourceFailed)])
        #expect(state(.available, series) == .noReading(.sourceFailed))
    }

    @Test func `a newest reading the source did not get is no reading`() {
        let series = VitalSeries(points: [Fix.point(58, 0.23), Fix.unknown(59)])
        #expect(state(.available, series) == .noReading(nil))
    }

    @Test func `a newest reading the source cannot cover is unavailable`() {
        let series = VitalSeries(points: [Fix.unknown(59, .notCovered)])
        #expect(state(.available, series) == .unavailable)
    }

    @Test func `a reading after a gap ends it`() {
        let series = VitalSeries(points: [Fix.point(50, 0.4), Fix.point(58, 0.23)], gaps: [Fix.gap(52, 60)])
        #expect(state(.available, series) == .value(0.23))
    }
}
