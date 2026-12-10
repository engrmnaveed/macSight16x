// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// A chart's legend key for a line that cannot be drawn (M1-12's second chart point, carried to M1-13): an unavailable
/// line keeps its key's name, draws no sample of the line, and says "unavailable", with the cause for VoiceOver; a line
/// not read yet keeps a normal key.
struct ChartKeyStateTests {
    private static let now = VitalsFixture.now

    /// A metric, the key's state for it, and what the key shows and reads.
    struct Case: Sendable, CustomTestStringConvertible {
        let availability: VitalAvailability
        let series: VitalSeries
        let state: ChartKeyState
        let drawsSample: Bool
        let shown: String?
        let spoken: String
        var testDescription: String {
            spoken
        }
    }

    @Test(arguments: [
        Case(
            availability: .available, series: VitalsFixture.flat(0.2), state: .available,
            drawsSample: true, shown: nil, spoken: "Sent"
        ),
        Case(
            availability: .available, series: .empty, state: .notReadYet,
            drawsSample: true, shown: nil, spoken: "Sent, not read yet"
        ),
        Case(
            availability: .available,
            series: VitalSeries(
                readInterval: 1,
                points: [VitalPoint(time: now.addingTimeInterval(5), reading: .known(1))]
            ),
            state: .notReadYet, drawsSample: true, shown: nil, spoken: "Sent, not read yet"
        ),
        Case(
            availability: .notAnsweredYet, series: VitalsFixture.flat(0.2), state: .notReadYet,
            drawsSample: true, shown: nil, spoken: "Sent, not read yet"
        ),
        Case(
            availability: .unavailable(.notOnThisMac), series: VitalsFixture.flat(0.2),
            state: .unavailable(.notOnThisMac), drawsSample: false, shown: "unavailable",
            spoken: "Sent, not available on this Mac"
        ),
        Case(
            availability: .unavailable(.notSupportedBySystem), series: .empty,
            state: .unavailable(.notSupportedBySystem), drawsSample: false, shown: "unavailable",
            spoken: "Sent, not available on this version of macOS"
        ),
        Case(
            availability: .unavailable(nil), series: .empty, state: .unavailable(nil),
            drawsSample: false, shown: "unavailable", spoken: "Sent, not available"
        ),
    ])
    func `a key says what its line can show`(test: Case) {
        let metric = VitalMetric(unit: .bytesPerSecond, availability: test.availability, series: test.series)
        let state = ChartKeyState(metric: metric, at: Self.now)
        #expect(state == test.state)
        #expect(state.drawsLineSample == test.drawsSample)
        #expect(state.shownNote == test.shown)
        #expect(state.spoken("Sent") == test.spoken)
    }
}
