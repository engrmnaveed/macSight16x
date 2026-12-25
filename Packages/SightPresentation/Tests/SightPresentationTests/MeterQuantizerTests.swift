// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightPresentation
import SightUI
import Testing

/// From readings to the meter's picture: the rows of design-system §3, a row with no value unlit, and the damping
/// of spike S5 §6.2.
@Suite(.hangCeiling)
struct MeterQuantizerTests {
    typealias Fix = Meter

    /// The picture of one set of readings, on a quantizer that has seen nothing before.
    static func firstPicture(_ readings: MeterReadings) -> MeterPicture {
        var quantizer = MeterQuantizer()
        return quantizer.picture(for: readings)
    }

    /// The CPU row's level after each of a run of shares, read a second apart.
    static func cpuLevels(_ shares: [Double?]) -> [Int] {
        var quantizer = MeterQuantizer()
        return shares.enumerated().map { second, share in
            quantizer.picture(for: Fix.readings(at: Fix.at(second), cpu: share)).rows[0]
        }
    }

    // MARK: - Rows

    @Test func `the calm sample lights one, two and some network cells, and no agents`() {
        let picture = Self.firstPicture(Fix.readings(at: Fix.start))
        #expect(picture.rows[0] == 1)
        #expect(picture.rows[1] == 2)
        #expect(picture.rows[3] == 0)
    }

    /// Memory at warning is three cells and at critical four, whatever the share; until pressure is known, and at
    /// normal, only the share counts.
    @Test(arguments: [
        (MemoryPressureState.notReadYet, 0.2, 1), (.notReadYet, 0.7, 2), (.normal, 0.2, 1), (.normal, 0.7, 2),
        (.noReading, 0.7, 2), (.unavailable(nil), 0.2, 1), (.elevated, 0.2, 3), (.elevated, 0.7, 3), (.high, 0.2, 4),
    ])
    func `memory follows pressure, then the share`(pressure: MemoryPressureState, share: Double, cells: Int) {
        let picture = Self.firstPicture(Fix.readings(at: Fix.start, memory: share, pressure: pressure))
        #expect(picture.rows[1] == cells)
    }

    @Test func `pressure at warning or critical is a value even when the share has none`() {
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, memory: nil, pressure: .elevated)).rows[1] == 3)
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, memory: nil, pressure: .high)).rows[1] == 4)
    }

    @Test func `network is received plus sent against the peak`() {
        // Against the 100 KB/s floor: 2 + 7 KB/s is 9 KB/s, and 4 · ln 9 ÷ ln 100 is 1.9, two cells, whichever way
        // each goes. 2 KB/s alone is one: 4 · ln 2 ÷ ln 100 is 0.6.
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, received: 2000, sent: 7000)).rows[2] == 2)
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, received: 7000, sent: 2000)).rows[2] == 2)
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, received: 2000, sent: 0)).rows[2] == 1)
        // 0.4 + 0.3 KB/s is under 1 KB/s.
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, received: 400, sent: 300)).rows[2] == 0)
    }

    @Test func `agents are unlit until M2`() {
        let busy = Self.firstPicture(Fix.readings(at: Fix.start, cpu: 1, memory: 1, pressure: .high))
        #expect(busy.rows == [4, 4, 4, 0])
    }

    // MARK: - No value

    /// Decision #43: a row with no current value is drawn unlit, never as a level it does not have.
    @Test func `a row with no current reading is unlit`() {
        let picture = Self.firstPicture(Fix.readings(at: Fix.start, cpu: nil, memory: nil, received: nil, sent: 0))
        #expect(picture.rows == [0, 0, 0, 0])
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, sent: nil)).rows[2] == 0)
    }

    @Test func `a reading that is not current, or cannot be right, is unlit`() {
        // Read every second, so a reading more than three seconds old no longer stands for now.
        let old = Fix.readings(at: Fix.start)
        let readings = MeterReadings(
            now: Fix.at(4),
            cpu: old.cpu,
            memory: Fix.metric(.fraction, 1.5, at: Fix.at(4)),
            memoryPressure: .normal,
            received: Fix.metric(.bytesPerSecond, -1, at: Fix.at(4)),
            sent: Fix.metric(.bytesPerSecond, 0, at: Fix.at(4))
        )
        #expect(Self.firstPicture(readings).rows == [0, 0, 0, 0])
    }

    @Test func `a source that cannot read leaves its row unlit`() {
        let cpu = VitalMetric(unit: .fraction, availability: .unavailable(.notSupportedBySystem), series: .empty)
        let notAnswered = VitalMetric(unit: .fraction, availability: .notAnsweredYet, series: .empty)
        let base = Fix.readings(at: Fix.start)
        let readings = MeterReadings(
            now: Fix.start, cpu: cpu, memory: notAnswered, memoryPressure: .notReadYet,
            received: base.received, sent: base.sent
        )
        let picture = Self.firstPicture(readings)
        #expect(picture.rows[0] == 0)
        #expect(picture.rows[1] == 0)
    }

    // MARK: - Damping (S5 §6.2)

    @Test func `the first value shows at once`() {
        #expect(Self.cpuLevels([0.27]) == [2])
        #expect(Self.cpuLevels([0.23]) == [1])
    }

    @Test func `a value just past a boundary changes the row on its second read`() {
        #expect(Self.cpuLevels([0.23, 0.27, 0.27]) == [1, 1, 2])
        #expect(Self.cpuLevels([0.30, 0.24, 0.24]) == [2, 2, 1])
    }

    @Test func `a value past a boundary by more than 3 points changes the row at once`() {
        #expect(Self.cpuLevels([0.23, 0.29]) == [1, 2])
        #expect(Self.cpuLevels([0.30, 0.21]) == [2, 1])
        // From one cell to three: past 50% by more than the margin.
        #expect(Self.cpuLevels([0.23, 0.60]) == [1, 3])
    }

    @Test func `a jump that is near the far boundary moves as far as the margin allows, then the rest`() {
        // 51% is past 25% by far, but past 50% by one point: two cells first, three on the next read.
        #expect(Self.cpuLevels([0.23, 0.51, 0.51]) == [1, 2, 3])
    }

    @Test func `a value wavering 2 points around a boundary does not change the row`() {
        let wavering = (0 ..< 3600).map { $0.isMultiple(of: 2) ? 0.23 : 0.27 }
        #expect(Set(Self.cpuLevels(wavering)) == [1])
        let fromAbove = (0 ..< 3600).map { $0.isMultiple(of: 2) ? 0.27 : 0.23 }
        #expect(Set(Self.cpuLevels(fromAbove)) == [2])
    }

    @Test func `reads past opposite boundaries do not add up`() {
        // Two cells at 40%; then just past 50%, just under 25%, and so on: never twice in a row past the same one.
        #expect(Self.cpuLevels([0.40, 0.52, 0.24, 0.52, 0.24]) == [2, 2, 2, 2, 2])
    }

    @Test func `the same reading taken twice counts once`() {
        var quantizer = MeterQuantizer()
        _ = quantizer.picture(for: Fix.readings(at: Fix.start, cpu: 0.23))
        // The CPU point of the second second, seen again a second later with no newer point: one read, not two.
        let past = Fix.readings(at: Fix.at(1), cpu: 0.27)
        let again = MeterReadings(
            now: Fix.at(2), cpu: past.cpu, memory: past.memory, memoryPressure: .notReadYet,
            received: past.received, sent: past.sent
        )
        #expect(quantizer.picture(for: past).rows[0] == 1)
        #expect(quantizer.picture(for: again).rows[0] == 1)
        #expect(quantizer.picture(for: Fix.readings(at: Fix.at(3), cpu: 0.27)).rows[0] == 2)
    }

    @Test func `after a stretch with no value the next value shows at once`() {
        #expect(Self.cpuLevels([0.23, nil, 0.27]) == [1, 0, 2])
    }

    @Test func `memory's share is damped at its boundary, and pressure is not`() {
        var quantizer = MeterQuantizer()
        let reads: [(share: Double, pressure: MemoryPressureState)] = [
            (0.49, .normal), (0.51, .normal), (0.49, .normal), (0.51, .elevated), (0.51, .normal),
        ]
        let levels = reads.enumerated().map { second, read in
            quantizer.picture(for: Fix.readings(at: Fix.at(second), memory: read.share, pressure: read.pressure))
                .rows[1]
        }
        // Warning shows at once, and the share's own damping goes on underneath it.
        #expect(levels == [1, 1, 1, 3, 2])
    }

    @Test func `network is damped on its log scale`() {
        var quantizer = MeterQuantizer()
        let peak = 1_000_000.0
        // Fill the hour's peak with 1 MB/s, so the boundaries are the ones the boundary tests pin.
        quantizer.recordNetworkHour(
            received: Fix.series([(Fix.at(-60), peak)]),
            sent: Fix.series([(Fix.at(-60), 0)]),
            now: Fix.start
        )
        let rates = [25000.0, 33000, 33000, 25000, 60000]
        let levels = rates.enumerated().map { second, rate in
            quantizer.picture(for: Fix.readings(at: Fix.at(second), received: rate, sent: 0)).rows[2]
        }
        // 25 KB/s is two cells. 33 KB/s is just past the boundary at 31.6: three on its second read. Back to 25 is
        // past by more than the margin, and 60 KB/s is well past 31.6.
        #expect(levels == [2, 2, 3, 2, 3])
    }

    /// A stretch with no network value clears the row's damping, as it does the others': the next value shows at once.
    @Test func `after a stretch with no network value the next value shows at once`() {
        var quantizer = MeterQuantizer()
        quantizer.recordNetworkHour(
            received: Fix.series([(Fix.at(-60), 1_000_000)]),
            sent: Fix.series([(Fix.at(-60), 0)]),
            now: Fix.start
        )
        let reads: [Double?] = [25000, nil, 33000]
        let levels = reads.enumerated().map { second, rate in
            quantizer.picture(for: Fix.readings(at: Fix.at(second), received: rate, sent: 0)).rows[2]
        }
        // 33 KB/s is just past the boundary at 31.6 KB/s: kept at two cells after 25 KB/s, but shown at once as three
        // after a read with no value.
        #expect(levels == [2, 0, 3])
    }

    // MARK: - The network peak

    /// The rates the meter reads live go into the peak, as the hour at start does: a burst sets the scale for the
    /// hour after it.
    @Test func `a live burst sets the peak for the hour after it`() {
        var quantizer = MeterQuantizer()
        let level = { (seconds: Int, rate: Double) in
            quantizer.picture(for: Fix.readings(at: Fix.at(seconds), received: rate, sent: 0)).rows[2]
        }
        #expect(level(0, 10_000_000) == 4)
        // 50 KB/s against the burst's 10 MB/s: 4 · ln 50 ÷ ln 10,000 is 1.7, two cells. Without the burst it would be
        // measured against the 100 KB/s floor and fill the row.
        #expect(level(120, 50000) == 2)
        #expect(level(3600 + 120, 50000) == 4)
    }

    @Test func `the peak is filled from the hour at start`() {
        var quantizer = MeterQuantizer()
        // A burst of 10 MB/s half an hour ago, and 90 KB/s now: 4 · ln 90 ÷ ln 10,000 is 1.95, two cells.
        quantizer.recordNetworkHour(
            received: Fix.series([(Fix.at(-1800), 10_000_000), (Fix.at(-1799), 20000)]),
            sent: Fix.series([(Fix.at(-1800), 0), (Fix.at(-1799), 0)]),
            now: Fix.start
        )
        #expect(quantizer.picture(for: Fix.readings(at: Fix.start, received: 90000, sent: 0)).rows[2] == 2)
        // With no hour behind it, 90 KB/s is measured against the 100 KB/s floor, and fills the row.
        #expect(Self.firstPicture(Fix.readings(at: Fix.start, received: 90000, sent: 0)).rows[2] == 4)
    }

    @Test func `a burst stops counting once it is an hour old`() {
        var quantizer = MeterQuantizer()
        quantizer.recordNetworkHour(
            received: Fix.series([(Fix.start, 10_000_000)]),
            sent: Fix.series([(Fix.start, 0)]),
            now: Fix.start
        )
        let level = { (seconds: Int) in
            quantizer.picture(for: Fix.readings(at: Fix.at(seconds), received: 90000, sent: 0)).rows[2]
        }
        // 59 minutes on, the burst's minute is still in the hour; 60 minutes on, it is not, and the floor is the peak.
        // The jump from two cells to four is past the margin, so it shows at once.
        #expect(level(59 * 60) == 2)
        #expect(level(60 * 60) == 4)
    }

    @Test func `the hour counts only reads where both directions have a value that can be right`() {
        var quantizer = MeterQuantizer()
        // Sent unknown; sent read at another time; received infinite; sent below zero.
        quantizer.recordNetworkHour(
            received: Fix.series([
                (Fix.at(-600), 10_000_000), (Fix.at(-300), 10_000_000), (Fix.at(-120), .infinity),
                (Fix.at(-60), 10_000_000),
            ]),
            sent: Fix.series([(Fix.at(-600), nil), (Fix.at(-299), 0), (Fix.at(-120), 0), (Fix.at(-60), -1)]),
            now: Fix.start
        )
        #expect(quantizer.picture(for: Fix.readings(at: Fix.start, received: 90000, sent: 0)).rows[2] == 4)
    }

    @Test func `a point after now or more than an hour old does not count toward the peak`() {
        var quantizer = MeterQuantizer()
        quantizer.recordNetworkHour(
            received: Fix.series([(Fix.at(-3700), 10_000_000), (Fix.at(60), 10_000_000)]),
            sent: Fix.series([(Fix.at(-3700), 0), (Fix.at(60), 0)]),
            now: Fix.start
        )
        #expect(quantizer.picture(for: Fix.readings(at: Fix.start, received: 90000, sent: 0)).rows[2] == 4)
    }

    @Test func `the peak keeps sixty minutes, however long it runs`() {
        var peak = NetworkPeak()
        for minute in 0 ..< 180 {
            peak.record(Double(minute), at: Fix.at(minute * 60), now: Fix.at(minute * 60))
        }
        #expect(peak.minutesKept == NetworkPeak.minutes)
        #expect(peak.peak(at: Fix.at(179 * 60)) == 179)
        // The hour that ends at minute 150 keeps minutes 120 to 150 of those left; minutes after it do not count.
        #expect(peak.peak(at: Fix.at(150 * 60)) == 150)
    }

    @Test func `a minute leaves the peak an hour after it, even before its slot is reused`() {
        var peak = NetworkPeak()
        peak.record(9_000_000, at: Fix.start, now: Fix.start)
        peak.record(5000, at: Fix.at(30 * 60), now: Fix.at(30 * 60))
        #expect(peak.peak(at: Fix.at(59 * 60 + 59)) == 9_000_000)
        #expect(peak.peak(at: Fix.at(60 * 60)) == 5000)
    }

    @Test func `a rate dated after now is not kept for when its minute comes`() {
        var peak = NetworkPeak()
        peak.record(9_000_000, at: Fix.at(90), now: Fix.start)
        #expect(peak.peak(at: Fix.at(90)) == nil)
        #expect(peak.minutesKept == 0)
    }

    @Test func `a clock set back more than an hour does not block the minutes it returns to`() {
        var peak = NetworkPeak()
        peak.record(9_000_000, at: Fix.at(120 * 60), now: Fix.at(120 * 60))
        // Back to minute 0, which shares a slot with minute 120: the later minute is not kept over it.
        peak.record(5000, at: Fix.start, now: Fix.start)
        #expect(peak.peak(at: Fix.start) == 5000)
    }
}
